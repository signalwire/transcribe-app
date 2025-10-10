from flask import request, jsonify
from app import db, socketio
from app.api import calls_bp
from app.models import Call, Transcription
from app.services.signalwire_api import get_signalwire_api
from app.utils.decorators import require_auth, validate_json
import logging

logger = logging.getLogger(__name__)


@calls_bp.route('/initiate', methods=['POST'])
@require_auth
@validate_json('destination', 'destination_type')
def initiate_call():
    """Initiate a new outbound call."""
    logger.info("INITIATE CALL REQUEST")
    try:
        data = request.get_json()
        destination = data.get('destination')
        destination_type = data.get('destination_type')
        auto_transcribe = data.get('auto_transcribe', False)

        logger.info(f"Call params: dest={destination}, type={destination_type}, auto_transcribe={auto_transcribe}")

        # Validate destination type
        if destination_type not in ['phone', 'sip']:
            return jsonify({'error': 'Invalid destination_type. Must be "phone" or "sip"'}), 400

        # Get SignalWire API client
        sw_api = get_signalwire_api()

        # Always use the initial-call SWML which handles everything
        base_url = request.host_url.rstrip('/')
        swml_url = f"{base_url}/api/swml/initial-call"

        # Use our own webhook endpoint for call state events
        status_callback = f"{base_url}/api/webhooks/call-status"

        # Create call via SignalWire API
        logger.info(f"Calling SignalWire API with swml_url={swml_url}, status_callback={status_callback}")
        sw_call = sw_api.create_call(
            to=destination,
            swml_url=swml_url,
            status_callback=status_callback
        )

        # Extract call_id (SignalWire uses call_id, not call_sid like Twilio)
        call_id = sw_call.sid if hasattr(sw_call, 'sid') else str(sw_call.get('call_id', ''))
        logger.info(f"SignalWire returned call_id: {call_id}")
        logger.info(f"Full SignalWire response object: {sw_call.__dict__ if hasattr(sw_call, '__dict__') else sw_call}")

        # Save call to database
        call = Call(
            user_id=request.current_user.id,
            signalwire_call_sid=call_id,  # Despite the column name, this stores call_id
            destination=destination,
            destination_type=destination_type,
            status='initiated',
            transcription_active=True  # Always true now
        )
        db.session.add(call)
        db.session.commit()

        logger.info(f"Call saved to DB with id={call.id}, signalwire_call_sid={call.signalwire_call_sid}")

        # Emit call initiated event
        socketio.emit('call_initiated', {
            'call_sid': call_id,  # Frontend expects call_sid but we send call_id
            'destination': destination,
            'user_id': request.current_user.id
        }, room=request.current_user.id)

        return jsonify({
            'success': True,
            'call_id': call_id,  # This is the SignalWire call_id that should be used for events
            'call_sid': call_id,  # Keep for compatibility (frontend expects call_sid)
            'destination': destination,
            'status': 'initiated'
        }), 201

    except Exception as e:
        logger.error(f"Failed to initiate call: {str(e)}")
        return jsonify({'error': f'Failed to initiate call: {str(e)}'}), 500


@calls_bp.route('/<call_sid>/transcription', methods=['PUT'])
@require_auth
@validate_json('action')
def update_transcription(call_sid):
    """Control transcription for an active call."""
    try:
        data = request.get_json()
        action = data.get('action')

        # Validate action
        if action not in ['start', 'stop', 'summarize']:
            return jsonify({'error': 'Invalid action. Must be "start", "stop", or "summarize"'}), 400

        # Find call and verify ownership
        call = Call.find_by_sid(call_sid)
        if not call:
            return jsonify({'error': 'Call not found'}), 404

        if call.user_id != request.current_user.id:
            return jsonify({'error': 'Unauthorized'}), 403

        # Get SignalWire API client
        sw_api = get_signalwire_api()

        # Handle different actions using direct API calls
        base_url = request.host_url.rstrip('/')

        if action == 'start':
            # Start transcription
            webhook_url = f"{base_url}/api/webhooks/transcription"
            sw_api.start_transcription(call_sid, webhook_url)
        elif action == 'stop':
            # Stop transcription
            sw_api.stop_transcription(call_sid)
        elif action == 'summarize':
            # Request summary
            webhook_url = f"{base_url}/api/webhooks/summary"
            prompt = data.get('prompt', 'Summarize the key points of this conversation.')
            sw_api.summarize_call(call_sid, webhook_url, prompt)

        # Update transcription status in database
        if action == 'start':
            call.transcription_active = True
        elif action == 'stop':
            call.transcription_active = False

        db.session.commit()

        # Emit transcription control event
        socketio.emit('transcription_control', {
            'call_sid': call_sid,
            'action': action
        }, room=call_sid)

        return jsonify({
            'success': True,
            'call_sid': call_sid,
            'action': action,
            'message': f'Transcription {action} successful'
        }), 200

    except Exception as e:
        logger.error(f"Failed to update transcription: {str(e)}")
        return jsonify({'error': f'Failed to update transcription: {str(e)}'}), 500


@calls_bp.route('/<call_sid>', methods=['GET'])
@require_auth
def get_call(call_sid):
    """Get call details."""
    try:
        # Find call and verify ownership
        call = Call.find_by_sid(call_sid)
        if not call:
            return jsonify({'error': 'Call not found'}), 404

        if call.user_id != request.current_user.id:
            return jsonify({'error': 'Unauthorized'}), 403

        # Get transcriptions for the call
        transcriptions = Transcription.find_by_call(call.id)

        return jsonify({
            'call': call.to_dict(),
            'transcriptions': [t.to_dict() for t in transcriptions]
        }), 200

    except Exception as e:
        logger.error(f"Failed to get call details: {str(e)}")
        return jsonify({'error': f'Failed to get call details: {str(e)}'}), 500


@calls_bp.route('', methods=['GET'])
@calls_bp.route('/', methods=['GET'])
@require_auth
def list_calls():
    """List all calls for the current user."""
    try:
        # Get pagination parameters
        page = request.args.get('page', 1, type=int)
        per_page = request.args.get('per_page', 10, type=int)
        search = request.args.get('search', '').strip()

        # Query calls for the user
        from app import db
        from app.models.transcription import Transcription

        query = db.session.query(Call).filter_by(user_id=request.current_user.id)

        # Add search functionality
        if search:
            # Search in destination, status, summary, and transcription content
            query = query.outerjoin(Transcription).filter(
                db.or_(
                    Call.destination.ilike(f'%{search}%'),
                    Call.status.ilike(f'%{search}%'),
                    Call.summary.ilike(f'%{search}%'),
                    Transcription.transcript.ilike(f'%{search}%')
                )
            ).distinct()

        calls = query.order_by(Call.created_at.desc()) \
                    .paginate(page=page, per_page=per_page, error_out=False)

        # Prepare call data with transcription content
        calls_data = []
        for call in calls.items:
            call_dict = call.to_dict()
            # Add full transcript for search purposes
            if call.transcriptions:
                full_transcript = Transcription.get_full_transcript(call.id)
                call_dict['full_transcript'] = full_transcript
            else:
                call_dict['full_transcript'] = ''
            calls_data.append(call_dict)

        return jsonify({
            'calls': calls_data,
            'total': calls.total,
            'page': page,
            'per_page': per_page,
            'pages': calls.pages
        }), 200

    except Exception as e:
        logger.error(f"Failed to list calls: {str(e)}")
        return jsonify({'error': f'Failed to list calls: {str(e)}'}), 500


@calls_bp.route('/<call_sid>/end', methods=['POST'])
@require_auth
def end_call(call_sid):
    """End an active call."""
    logger.info(f"END CALL REQUEST: call_sid={call_sid}")
    logger.info(f"Current user: {request.current_user.id if request.current_user else 'None'}")

    try:
        # Find call and verify ownership
        call = Call.find_by_sid(call_sid)
        logger.info(f"Found call in DB: {call.to_dict() if call else 'NOT FOUND'}")

        if not call:
            logger.error(f"Call not found in database: {call_sid}")
            return jsonify({'error': 'Call not found'}), 404

        if call.user_id != request.current_user.id:
            logger.error(f"Unauthorized: call.user_id={call.user_id}, current_user.id={request.current_user.id}")
            return jsonify({'error': 'Unauthorized'}), 403

        logger.info(f"Attempting to end call via SignalWire API: {call_sid}")

        # Get SignalWire API and end the call
        sw_api = get_signalwire_api()
        result = sw_api.end_call(call_sid)

        logger.info(f"SignalWire API response: {result}")

        # Update call status
        call.update_status('completed')
        db.session.commit()
        logger.info(f"Call status updated to 'completed' in database")

        # Emit call ended event
        socketio.emit('call_ended', {
            'call_sid': call_sid
        }, room=call_sid)

        return jsonify({
            'success': True,
            'call_sid': call_sid,
            'message': 'Call ended successfully'
        }), 200

    except Exception as e:
        logger.error(f"Failed to end call: {str(e)}")
        logger.error(f"Exception type: {type(e).__name__}")
        import traceback
        logger.error(f"Traceback: {traceback.format_exc()}")
        return jsonify({'error': f'Failed to end call: {str(e)}'}), 500


@calls_bp.route('/<call_sid>/transcript', methods=['GET'])
@require_auth
def get_full_transcript(call_sid):
    """Get the complete transcript for a call."""
    try:
        # Find call and verify ownership
        call = Call.find_by_sid(call_sid)
        if not call:
            return jsonify({'error': 'Call not found'}), 404

        if call.user_id != request.current_user.id:
            return jsonify({'error': 'Unauthorized'}), 403

        # Get full transcript
        transcript = Transcription.get_full_transcript(call.id)

        # Get summary if exists
        from app import db
        summary_record = db.session.query(Transcription).filter_by(
            call_id=call.id
        ).filter(Transcription.summary.isnot(None)).first()

        return jsonify({
            'call_sid': call_sid,
            'transcript': transcript,
            'summary': summary_record.to_dict() if summary_record else None
        }), 200

    except Exception as e:
        logger.error(f"Failed to get transcript: {str(e)}")
        return jsonify({'error': f'Failed to get transcript: {str(e)}'}), 500