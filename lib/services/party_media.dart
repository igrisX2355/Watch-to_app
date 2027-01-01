import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'framework_client.dart';

class PartyMedia {
  PartyMedia(this.api,this.changed,{this.nativeCommand, bool? androidCapture})
      : _androidCapture = androidCapture ?? Platform.isAndroid;
  final Map<String,dynamic> Function(String, Map<String,dynamic>)? nativeCommand;
  final bool _androidCapture;
  final FrameworkClient api;
  final VoidCallback changed;
  static const channel=MethodChannel('watchto/media');
  late final _library=DynamicLibrary.open(Platform.isWindows?'watchto_media.dll':'libwatchto_media.so');
  late final _command=_library.lookupFunction<Pointer<Utf8> Function(Pointer<Utf8>),Pointer<Utf8> Function(Pointer<Utf8>)>('watchto_command');
  late final _free=_library.lookupFunction<Void Function(Pointer<Utf8>),void Function(Pointer<Utf8>)>('watchto_free');
  late final _read=_library.lookupFunction<UintPtr Function(Pointer<Uint8>,UintPtr),int Function(Pointer<Uint8>,int)>('watchto_frame');
  Pointer<Uint8>? _buffer;
  Timer? _timer;
  Timer? _voiceRenewal, _screenRenewal;
  bool _managedVoice=false, _canPublish=false;
  String? room;
  bool mic=false,speaker=true,connected=false,publishing=false,viewing=false;
  String? error,input,output;
  String status='Voice off';
  int rtt=0;
  double volume=.8;
  Map<String,double> levels={};
  int _voiceEpoch=0,_videoEpoch=0;
  bool _wanted=false,_speaking=false,_connecting=false;
  Future<void>? _voiceJoin;
  Future<bool>? _micPermission;
  Future<void> _voiceUpdates = Future.value();
  bool _openingMic = false;
  int _micRequest = 0;
  static const _quietTicks = 3;
  int _silence = _quietTicks, _peerSilence = _quietTicks, _ticks = 0;
  bool get duckVideo =>
      connected &&
      ((mic && _silence < _quietTicks) ||
          (speaker && volume > 0 && _peerSilence < _quietTicks));

  void updateVoiceLevels(Map<String, double> samples) {
    levels = samples;
    final local = api.userId;
    _silence = mic && (samples[local] ?? 0) > .018 ? 0 : _silence + 1;
    final audible =
        speaker &&
        volume > 0 &&
        samples.entries.any(
          (entry) => entry.key != local && entry.value > .018,
        );
    _peerSilence = audible ? 0 : _peerSilence + 1;
  }

  int _retries = 0;
  bool _screenPaused = false, _startingVideo = false;
  bool _nativeVoiceRenewal = false;
  List<int> _size=[1920,1080];
  int? screenTexture;
  double get screenAspectRatio => _size.first / _size.last;

  Map<String,dynamic> _call(String action,[Map<String,dynamic> fields=const {}]){
    if (nativeCommand != null) {
      return nativeCommand!(action, fields);
    }
    final text=jsonEncode({'action':action,...fields}).toNativeUtf8();
    try{
      final result=_command(text);
      try{return jsonDecode(result.toDartString());}finally{_free(result);}
    }finally{malloc.free(text);}
  }
  Map<String,dynamic> devices()=>Platform.isWindows?_call('devices'):{};
  void attach(String id){
    room=id;error=null;
    if(_androidCapture)channel.setMethodCallHandler((call)async{
      if(call.method=='screenSize' && room==id && viewing){
        _size=List<int>.from(call.arguments as List);changed();return;
      }
      if(call.method!='projection' || room!=id || !publishing)return;
      if(call.arguments==null){await stopVideo();return;}
      _size=List<int>.from(call.arguments as List);
      try{await sharing(_screenPaused);}catch(_){/* Renew the lease after a transient outage. */}
    });
  }
  void _poll() {
    var polling = false;
    _timer ??= Timer.periodic(const Duration(milliseconds: 200), (_) async {
      if (polling) return;
      final id = room;
      if (id == null) return;
      polling = true;
      final epoch = _voiceEpoch;
      final request = _micRequest;
      try {
        final state = _call('status');
        if ((publishing || viewing) && state['screenDenied'] == true) {
          await stopVideo(signal: false);
          error = 'Screen access ended.';
          changed();
        }
        final previous = (connected, status, rtt ~/ 10, duckVideo, _speaking);
        final oldLevels = levels;
        if (_wanted) {
          connected = state['connected'] == true;
          if (_managedVoice && state['voicePublisher'] is bool) {
            _canPublish = state['voicePublisher'] == true;
            if (!_canPublish && mic) mute();
          }
          if (!_connecting && state['voiceDenied'] == true) {
            error = 'Voice relay rejected access. Check the relay project and signing key.';
            stopVoice();
            return;
          }
          if (connected) {
            _retries = 0;
            status = _managedVoice ? 'MoQ voice' : 'QUIC voice';
            _ticks = 0;
            rtt = state['rtt'];
            updateVoiceLevels(
              (state['levels'] as Map).map(
                (key, value) =>
                    MapEntry(key as String, (value as num).toDouble()),
              ),
            );
            final speaking = mic && _silence < _quietTicks;
            if (speaking != _speaking) {
              _speaking = speaking;
              final epoch = _voiceEpoch;
              unawaited(
                _signalVoice(id, !mic, speaking).catchError((failure) {
                  if (epoch == _voiceEpoch &&
                      failure is ApiException &&
                      [401, 403, 404].contains(failure.status)) {
                    mute();
                  }
                }),
              );
            }
          } else if (!_connecting && !_nativeVoiceRenewal && ++_ticks >= 45) {
            unawaited(_retryVoice());
          } else if (!_connecting) {
            status = 'Connecting voice…';
          }
        }
        if (_androidCapture && _wanted && !_connecting) {
          final health = await channel.invokeMethod<Object?>('voiceStatus')
              .timeout(const Duration(seconds: 2));
          if (epoch != _voiceEpoch || room != id || !_wanted) return;
          if (health is! Map) throw StateError('Invalid voice device status');
          if (health['recovering'] == true) {
            if (health['output'] != true) {
              status = 'Reconnecting voice output…';
            } else if (mic && health['capture'] != true) {
              status = 'Reconnecting microphone…';
            }
          }
          if (health['output'] != true && health['recovering'] != true) {
            stopVoice();
            error = 'Voice output stopped. Join voice to retry.';
            changed();
            return;
          }
          if (mic && !_openingMic && request == _micRequest && health['capture'] != true && health['recovering'] != true) {
            mute();
            error = 'Microphone stopped. Tap to retry.';
            changed();
          }
        }
        if (previous != (connected, status, rtt ~/ 10, duckVideo, _speaking) ||
            levels.length != oldLevels.length ||
            levels.entries.any(
              (sample) =>
                  (sample.value - (oldLevels[sample.key] ?? 0)).abs() > .025,
            )) {
          changed();
        }
      } catch (_) {
        if (epoch == _voiceEpoch && room == id && _wanted) {
          stopVoice();
          error = 'Voice device unavailable. Join voice to retry.';
          changed();
        }
      } finally {
        polling = false;
      }
    });
  }

  Future<void> _retryVoice() async {
    if (!_wanted || _connecting) return;
    if (_retries >= 2) {
      error = 'Voice unavailable. Check your network and try again.';
      stopVoice();
      return;
    }
    _retries++;
    await joinVoice();
  }
  void _scheduleVoiceRenewal(String id,int epoch){
    _voiceRenewal?.cancel();
    _voiceRenewal=Timer(const Duration(seconds:12),()async{
      if(epoch!=_voiceEpoch || room!=id || !_wanted)return;
      try{
        final grant=await api.relay(id);
        if(epoch!=_voiceEpoch || room!=id)return;
        if(grant['publisher']!=_canPublish){
          if(grant['publisher']!=true && mic)mute();
          await joinVoice();
          return;
        }
        if(_call('renewVoice',{'ticket':grant['ticket']})['renewed']!=true){
          await _retryVoice();
          return;
        }
        _scheduleVoiceRenewal(id,epoch);
      }on ApiException catch(failure){
        if(epoch!=_voiceEpoch)return;
        if(failure.status==401 || failure.status==403 || failure.status==404){
          stopVoice();
        }else{await _retryVoice();}
      }catch(_){if(epoch==_voiceEpoch)await _retryVoice();}
    });
  }
  void _scheduleScreenRenewal(String id,int epoch,bool publish,{Duration delay=const Duration(seconds:12),int failures=0}){
    _screenRenewal?.cancel();
    _screenRenewal=Timer(delay,()async{
      if(epoch!=_videoEpoch || room!=id)return;
      try{
        final grant=await api.screen(id);
        if(epoch!=_videoEpoch || room!=id)return;
        if(grant['publisher']!=publish){await stopVideo(signal:false);return;}
        if(_call('renewScreen',{'ticket':grant['ticket']})['renewed']!=true){
          throw StateError('Screen session ended');
        }
        if(publish)await sharing(_screenPaused);
        if(epoch!=_videoEpoch || room!=id)return;
        error=null;
        final lifetime=(grant['expires_in'] as num?)?.toInt() ?? 30;
        _scheduleScreenRenewal(id,epoch,publish,delay:Duration(seconds:(lifetime~/3).clamp(1,12)));
      }catch(failure){
        if(epoch!=_videoEpoch || room!=id)return;
        if(failure is ApiException && [401,403,404].contains(failure.status)){
          await stopVideo(signal:false);error='Screen access ended.';changed();
          return;
        }
        // Keep the OS capture permission and native reconnect loop alive.
        _scheduleScreenRenewal(id,epoch,publish,delay:Duration(milliseconds:500 << failures.clamp(0,3)),failures:failures+1);
      }
    });
  }
  Future<void> _signalVoice(String id, bool muted, bool speaking) {
    final update = _voiceUpdates.then((_) async {
      if (speaking && (room != id || !mic)) return;
      await api.voice(id, muted, speaking);
    });
    _voiceUpdates = update.catchError((_) {});
    return update;
  }
  Future<void> joinVoice() {
    final pending = _voiceJoin;
    if (pending != null) return pending;
    late final Future<void> joining;
    joining = _joinVoice().whenComplete(() {
      if (identical(_voiceJoin, joining)) _voiceJoin = null;
    });
    _voiceJoin = joining;
    return joining;
  }
  Future<void> _joinVoice() async {
    final id=room;if(id==null || _connecting)return;
    final epoch=++_voiceEpoch;
    _ticks = 0;
    connected = false;
    _voiceRenewal?.cancel();
    _connecting=true;_wanted=true;error=null;status='Connecting voice…';changed();
    try {
      final origin=Uri.parse(api.baseUrl);
      if(origin.scheme!='https' && !['127.0.0.1','localhost','::1'].contains(origin.host))throw StateError('HTTPS required');
      final relay=await api.relay(id);
      if(epoch!=_voiceEpoch)return;
      _managedVoice=relay['transport']=='moq';
      _canPublish=relay['publisher']==true;
      if(_managedVoice && !_canPublish && mic)mute();
      final result = _call('voice',{...relay,if(!_managedVoice)...{'host':origin.host,'token':api.token},'api_url':api.baseUrl,'api_token':api.token,'room':id,'user':api.userId,'input':input,'output':output});
      if (result['ok'] == false) throw StateError('Voice engine rejected session');
      _nativeVoiceRenewal=result['nativeRenewal']==true;
      if(_managedVoice && !_nativeVoiceRenewal)_scheduleVoiceRenewal(id,epoch);
      if(_androidCapture)await channel.invokeMethod('speaker');
      if(epoch!=_voiceEpoch)return;
      _controls();_poll();
    }catch(_){if(epoch==_voiceEpoch){stopVoice();error='Voice unavailable. Check relay configuration and network.';}}
    finally{if(epoch==_voiceEpoch)_connecting=false;changed();}
  }
  void _controls(){if(_wanted)_call('controls',{'mic':mic,'speaker':speaker,'volume':(volume*100).round()});}
  void setVolume(double value){volume=value;_controls();changed();}
  Future<void> toggleSpeaker() async {
    if(!_wanted){speaker=true;await joinVoice();return;}
    speaker=!speaker;_controls();changed();
  }
  Future<bool> _requestMicrophone() {
    final pending = _micPermission;
    if (pending != null) return pending;
    late final Future<bool> permission;
    permission = channel.invokeMethod<bool>('mic', true)
        .then((allowed) => allowed == true).whenComplete(() {
      if (identical(_micPermission, permission)) _micPermission = null;
    });
    _micPermission = permission;
    return permission;
  }
  Future<void> toggleMic() async {
    final id=room;if(id==null)return;
    if(mic || _openingMic){mute();return;}
    final request = ++_micRequest;
    _openingMic = true;
    bool current() => request == _micRequest && _wanted && room == id;
    try{
      if(!_wanted || _connecting)await joinVoice();
      if(!current())return;
      if(_androidCapture && !await _requestMicrophone())throw StateError('Permission denied');
      if(!current()){
        if(_androidCapture && !mic && !_openingMic)await channel.invokeMethod('mic',false);
        return;
      }
      await _signalVoice(id,false,false);
      if(!current())return;
      if(_managedVoice && !_canPublish){
        await joinVoice();
        if(!current())return;
        if(!_canPublish){mute();return;}
      }
      mic=true;error=null;_controls();changed();
    }catch(_){if(current()){mute();error='Microphone unavailable or muted by leader.';changed();}}
    finally{if(request==_micRequest)_openingMic=false;}
  }
  void mute(){
    _micRequest++;_openingMic=false;
    _silence = _quietTicks;
    mic=false;_speaking=false;
    if(_wanted){_controls();if(_androidCapture)channel.invokeMethod<bool>('mic',false).ignore();}
    if(room!=null && _wanted)unawaited(_signalVoice(room!,true,false).catchError((_){}));
    changed();
  }
  void stopVoice(){
    if(!_wanted)return;
    _micRequest++;_openingMic=false;_voiceJoin=null;
    _silence = _peerSilence = _quietTicks;
    if(!publishing && !viewing){_timer?.cancel();_timer=null;}
    _voiceRenewal?.cancel();_managedVoice=false;_canPublish=false;
    _retries = 0;
    _voiceEpoch++;_connecting=false;mic=false;_speaking=false;connected=false;_wanted=false;levels={};status='Voice off';
    try{_call('stopVoice');}catch(_){}
    if(_androidCapture)unawaited(channel.invokeMethod<void>('stopVoice').catchError((_ ){}));
    if(room!=null)unawaited(_signalVoice(room!,true,false).catchError((_ ){}));
    changed();
  }
  Future<void> video(bool publish)async{
    final id=room;if(id==null || viewing || publishing || _startingVideo)return;
    final epoch=++_videoEpoch;
    error=null;_startingVideo=true;_screenPaused=false;
    try{
      final credentials=await api.screen(id);
      if(epoch!=_videoEpoch || room!=id || credentials['publisher']!=publish)return;
      final started=_call('screen',{...credentials,if(publish && _androidCapture)'codec':'avc','api_url':api.baseUrl,'api_token':api.token,'room':id});
      if(started['ok']!=true)throw StateError('Native screen unavailable');
      if(credentials['transport']=='moq' && started['nativeRenewal']!=true)_scheduleScreenRenewal(id,epoch,publish);
      publishing=publish;viewing=!publish;
      if(!publish && _androidCapture){
        final texture=await channel.invokeMethod<int>('screenTexture');
        if(epoch!=_videoEpoch || room!=id){await channel.invokeMethod('closeScreenTexture');return;}
        screenTexture=texture;
      }
      _poll();
      if(publish){
        if(_androidCapture){
          if(await channel.invokeMethod<bool>('share')!=true){await stopVideo();return;}
        }else{await sharing(false);}
      }
      for(var attempt=0;attempt<60;attempt++){
        if(epoch!=_videoEpoch)return;
        if(_call('status')['screen']==true){changed();return;}
        await Future<void>.delayed(const Duration(milliseconds:200));
      }
      // Native transport keeps recovering without making the user grant capture again.
      if(epoch==_videoEpoch){error='Reconnecting screen…';changed();}
    }catch(_){if(epoch==_videoEpoch){await stopVideo();error='Screen unavailable. Check MoQ relay and capture permission.';changed();}}
    finally{if(epoch==_videoEpoch)_startingVideo=false;}
  }
  Future<void> sharing(bool pause)async{
    if(room==null||!publishing)return;
    _screenPaused=pause;
    _call('pause',{'paused':pause,'width':_size.first,'height':_size.last});
    await api.setSharing(room!,{'status':pause?'paused':'live','width':_size.first,'height':_size.last});
  }
  Future<void> stopVideo({bool signal=true})async{
    _screenRenewal?.cancel();
    final id=room;final host=publishing;
    _videoEpoch++;publishing=false;viewing=false;_startingVideo=false;
    if(screenTexture!=null){
      screenTexture=null;
      await channel.invokeMethod('closeScreenTexture');
    }
    if(!_wanted){_timer?.cancel();_timer=null;}
    try{_call('stopScreen');}catch(_){}
    if(_buffer!=null){malloc.free(_buffer!);_buffer=null;}
    if(host && _androidCapture)await channel.invokeMethod('stopScreen');
    if(host && signal && id!=null){try{await api.setSharing(id,{'status':'stopped'});}catch(_){error='Could not update sharing state';}}
    changed();
  }
  Uint8List? frame(){
    if(!viewing)return null;
    final buffer=_buffer??=malloc<Uint8>(2000000);
    final length=_read(buffer,2000000);
    return length==0?null:Uint8List.fromList(buffer.asTypedList(length));
  }
  void detach(){
    _timer?.cancel();_timer=null;
    if(room==null)return;
    room=null;
    if(_androidCapture)channel.setMethodCallHandler(null);
    stopVoice();if(publishing||viewing)unawaited(stopVideo(signal:false));
    _videoEpoch++;
    try{_call('stop');}catch(_){}
  }
}
