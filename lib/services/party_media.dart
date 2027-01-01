import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'framework_client.dart';
import 'diagnostics.dart';
import 'windows_media_worker.dart';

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
  bool get voiceJoined => _wanted;
  bool _openingMic=false;
  int _micRequest=0;
  List<String> routes=const [];
  String route='Auto';
  int _silence=0,_ticks=0;
  int _retries = 0;
  bool _nativeVoiceRenewal=false, _nativeScreenRenewal=false;
  List<int>? _size;
  static int _nextSession = 0;
  int get screenSession => _videoEpoch;
  bool screenStarting = false, screenPaused = false;
  bool _announced = false, _viewerWanted = false;
  int _screenRetries = 0, _silentSeconds = 0;
  Timer? _screenHealth, _retryScreen;
  String? screenError;
  Future<void> _updates = Future.value();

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
  Map<String,dynamic> devices()=>!_androidCapture && (Platform.isWindows || nativeCommand!=null)?_call('devices'):{};
  Future<Map<String, dynamic>> discoverDevices() async {
    if (nativeCommand != null || !Platform.isWindows) return devices();
    return Isolate.run(() => windowsMediaCommand('devices'));
  }
  Future<Map<String, dynamic>> diagnosticCommand(String action, [Map<String, Object?> fields = const {}]) async {
    if (nativeCommand != null) return _call(action, fields.cast<String, dynamic>());
    if (!Platform.isWindows) return {};
    return Isolate.run(() => windowsMediaCommand(action, fields));
  }
  void selectDevice({required bool microphone, required String? name}) {
    if (_androidCapture || (!Platform.isWindows && nativeCommand == null)) return;
    if (microphone) {
      input = name;
    } else {
      output = name;
    }
    _controls();
    changed();
  }
  void attach(String id){
    if(room!=null)detach();
    room=id;error=null;screenError=null;
    if(_androidCapture)channel.setMethodCallHandler((call)async{
      if(room!=id)return;
      if(call.method=='voiceControl' && _wanted){
        if(call.arguments=='leave'){
          stopVoice();
        }else{
          if(call.arguments=='failed')error='Microphone stopped. Tap to retry.';
          mute();
        }
        return;
      }
      if(call.method=='routes' && _wanted){
        routes=List<String>.from(call.arguments['routes'] as List);
        route=call.arguments['selected'] as String;
        changed();
        return;
      }
      if(call.method!='projection' || room!=id || !publishing)return;
      final event=call.arguments as Map;
      if(event['session']!=_videoEpoch)return;
      if(event['size']==null){await stopVideo();return;}
      _size=List<int>.from(event['size'] as List);
      if(_announced)await _publishState(id,_videoEpoch);
    });
  }
  Future<void> selectRoute(String value)async{
    if(!_wanted || !routes.contains(value))return;
    try{await channel.invokeMethod<void>('route',value);}
    catch(_){error='Audio route unavailable.';changed();}
  }
  void _poll(){
    _timer??=Timer.periodic(const Duration(milliseconds:200),(_){
      final id=room;
      if(id==null)return;
      final state=_call('status');
      if (!_androidCapture) {
        WindowsDiagnostics.record('voice.poll', state.cast<String, Object?>());
        if (state['input'] case final Map inputState) {
          WindowsDiagnostics.record('voice.input', inputState.cast<String, Object?>());
        }
      }
      final previous=(connected,status,rtt~/10,_speaking);
      final oldLevels=levels;
      if(_wanted){
        connected=state['connected']==true;
          if (_managedVoice && state['voicePublisher'] is bool) {
            _canPublish = state['voicePublisher'] == true;
            if (!_canPublish && mic) mute();
          }
        if (!_connecting && state['voiceDenied'] == true) {
          error = 'Voice relay rejected access. Check the relay project and signing key.';
          stopVoice();
          return;
        }
        if(connected){
          _retries = 0;
          status = switch ((mic && state['inputMissing'] == true, speaker && state['outputMissing'] == true)) {
            (true, true) => 'Reconnecting audio devices…',
            (true, false) => 'Reconnecting microphone…',
            (false, true) => 'Reconnecting speaker…',
            _ => _managedVoice ? 'MoQ voice' : 'QUIC voice',
          };
          if (mic && state['input'] is Map) {
            final inputState = state['input'] as Map;
            if (inputState['phase'] == 'failed') {
              status = inputState['category'] == 'ACCESS_DENIED'
                  ? 'Microphone access denied. Check Windows microphone privacy settings.'
                  : 'Microphone failed at ${inputState['stage'] ?? 'open'}. Retrying device…';
            }
          }
          _ticks=0;
          rtt=state['rtt'];
          levels=(state['levels'] as Map).map((key,value)=>MapEntry(key as String,(value as num).toDouble()));
          if((levels[api.userId]??0)>.018){_silence=0;}else{_silence++;}
          final speaking=mic && _silence<3;
          if(speaking!=_speaking){
            _speaking=speaking;
            final epoch=_voiceEpoch;
            unawaited(_signalVoice(id,!mic,speaking).catchError((failure){
              if(epoch==_voiceEpoch && failure is ApiException && [401,403,404].contains(failure.status))mute();
            }));
          }
        }else if(!_connecting && !_nativeVoiceRenewal && ++_ticks>=45){
          unawaited(_retryVoice());
        }else if(!_connecting){status='Connecting voice…';}
      }
      if(previous!=(connected,status,rtt~/10,_speaking) || levels.length!=oldLevels.length ||
          levels.entries.any((item)=>(item.value-(oldLevels[item.key]??0)).abs()>.025))changed();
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
  void _scheduleScreenRenewal(String id,int epoch,bool publish){
    _screenRenewal?.cancel();
    _screenRenewal=Timer(const Duration(seconds:12),()async{
      if(epoch!=_videoEpoch || room!=id)return;
      try{
        final grant=await api.screen(id);
        if(epoch!=_videoEpoch || room!=id)return;
        if(grant['publisher']!=publish){await stopVideo(signal:false);return;}
        if(_call('renewScreen',{'ticket':grant['ticket']})['renewed']!=true){
          throw StateError('Screen session ended');
        }
        _scheduleScreenRenewal(id,epoch,publish);
      }catch(_){
        if(epoch==_videoEpoch)await _screenFailure('Screen authorization expired.');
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
  void _controls(){if(_wanted)_call('controls',{'mic':mic,'speaker':speaker,'volume':(volume*100).round(),
    if(!_androidCapture)...{'input':input,'output':output}});}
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
    final request=++_micRequest;
    _openingMic=true;
    bool current()=>request==_micRequest && _wanted && room==id;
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
    }catch(_){if(current()){error='Microphone unavailable or muted by leader.';mute();}}
    finally{if(request==_micRequest)_openingMic=false;}
  }
  void mute(){
    _micRequest++;_openingMic=false;
    mic=false;_speaking=false;
    if(_wanted){_controls();if(_androidCapture)channel.invokeMethod<bool>('mic',false).ignore();}
    if(room!=null && _wanted)unawaited(_signalVoice(room!,true,false).catchError((_){}));
    changed();
  }
  void stopVoice(){
    if(!_wanted)return;
    _micRequest++;_openingMic=false;_voiceJoin=null;routes=const [];route='Auto';
    _timer?.cancel();_timer=null;
    _voiceRenewal?.cancel();_managedVoice=false;_canPublish=false;
    _retries = 0;
    _voiceEpoch++;_connecting=false;mic=false;_speaking=false;connected=false;_wanted=false;levels={};status='Voice off';
    try{_call('stopVoice');}catch(_){}
    if(_androidCapture)unawaited(channel.invokeMethod<void>('stopVoice').catchError((_ ){}));
    if(room!=null)unawaited(_signalVoice(room!,true,false).catchError((_ ){}));
    changed();
  }
  void reconcileScreen({required bool host,required String status}) {
    if(room==null)return;
    final wantViewer=!host && status!='stopped';
    if((publishing && !host) || (_viewerWanted && !wantViewer)){
      unawaited(stopVideo(signal:false));
    }
    if(!wantViewer)return;
    final paused=status=='paused';
    if(viewing && paused!=screenPaused && !screenStarting){
      _silentSeconds=0;
      _call('pause',{'paused':paused});
    }
    screenPaused=paused;
    if(!_viewerWanted){
      _viewerWanted=true;
      unawaited(video(false));
    }
  }

  Future<void> retryScreen() async {
    if(!_viewerWanted || viewing || publishing)return;
    _screenRetries=0;
    _retryScreen?.cancel();
    await video(false);
  }

  Future<void> video(bool publish)async{
    final id=room;if(id==null || viewing || publishing)return;
    final epoch=_videoEpoch=++_nextSession;
    publishing=publish;viewing=!publish;
    _viewerWanted=!publish;
    if(publish)screenPaused=false;
    screenStarting=true;screenError=null;_size=null;
    changed();
    try{
      final credentials=await api.screen(id);
      if(epoch!=_videoEpoch || room!=id)return;
      if(credentials['publisher']!=publish){await stopVideo(signal:false);return;}
      final started=_call('screen',{...credentials,'session':epoch,'api_url':api.baseUrl,'api_token':api.token,'room':id});
      if(started['ok']!=true)throw StateError('Screen initialization failed');
      _nativeScreenRenewal=started['nativeRenewal']==true;
      if(credentials['transport']=='moq' && !_nativeScreenRenewal)_scheduleScreenRenewal(id,epoch,publish);
      if(publish && _androidCapture){
        final allowed=await channel.invokeMethod<bool>('share',epoch);
        if(epoch!=_videoEpoch)return;
        if(allowed!=true){await stopVideo();return;}
      }
      for(var attempt=0;attempt<60;attempt++){
        if(epoch!=_videoEpoch)return;
        final status=_call('status');
        if(status['screenEnded']==true)throw StateError('Relay disconnected');
        if(status['size']!=null)_size=List<int>.from(status['size']);
        if(status['screen']==true && (!publish || _size!=null)){
          if(publish){
            _announced=true;
            await _publishState(id,epoch);
            if(epoch!=_videoEpoch)return;
          }else if(screenPaused){
            _call('pause',{'paused':true});
          }
          screenStarting=false;_silentSeconds=0;
          _monitorScreen(id,epoch);
          changed();return;
        }
        await Future<void>.delayed(const Duration(milliseconds:200));
      }
      throw StateError('Relay timeout');
    }catch(failure){
      if(epoch==_videoEpoch)await _screenFailure(failure is ApiException && failure.status==404
          ? 'Screen sharing is unavailable on this server.'
          : 'Screen unavailable. Check the relay and capture permission.');
    }
  }

  void _monitorScreen(String id,int epoch){
    var ticks=0;
    _screenHealth=Timer.periodic(const Duration(seconds:1),(_){
      if(epoch!=_videoEpoch)return;
      final status=_call('status');
      if(_nativeScreenRenewal){
        if(status['screenDenied']==true){unawaited(stopVideo(signal:false,failure:'Screen access ended.'));return;}
        if(status['screenEnded']==true){unawaited(_screenFailure('Screen connection ended.'));return;}
        final reconnecting=status['screen']!=true;
        final message=reconnecting?'Reconnecting screen…':null;
        if(screenError!=message){screenError=message;changed();}
        return;
      }
      if(status['screen']!=true || status['screenEnded']==true ||
          (viewing && !screenPaused && ++_silentSeconds>=8)){
        unawaited(_screenFailure('Screen connection lost.'));
        return;
      }
      ticks++;
      if(publishing){
        final size=status['size'];
        if(size!=null && (size[0]!=_size?.first || size[1]!=_size?.last)){
          _size=List<int>.from(size);
          unawaited(_publishState(id,epoch));
        }else if(ticks%12==0){
          unawaited(_publishState(id,epoch));
        }
      }
    });
  }

  Future<void> _screenFailure(String message)async{
    final retry=_viewerWanted;
    await stopVideo(failure:message,keepViewer:retry);
    if(!retry || !_viewerWanted || viewing || _screenRetries>=2)return;
    final epoch=_videoEpoch;
    _retryScreen=Timer(Duration(seconds:1<<_screenRetries++),(){
      if(epoch==_videoEpoch && _viewerWanted)unawaited(video(false));
    });
  }

  Future<void> _publishState(String id,int epoch) async {
    final size=_size!;
    final paused=screenPaused;
    final update=_updates.then((_)async{
      if(epoch!=_videoEpoch || !publishing)return;
      await api.setSharing(id,{'status':paused?'paused':'live','width':size.first,'height':size.last});
    });
    _updates=update.catchError((_){});
    try{await update;}catch(_){
      if(epoch==_videoEpoch && !_nativeScreenRenewal)await _screenFailure('Could not update sharing. Capture stopped.');
    }
  }

  Future<void> sharing(bool pause)async{
    final id=room,epoch=_videoEpoch;
    if(id==null || !publishing || !_announced || pause==screenPaused)return;
    screenPaused=pause;
    try{
      _call('pause',{'paused':pause});
      if(_androidCapture)await channel.invokeMethod<void>('pauseScreen',pause);
      if(epoch==_videoEpoch)await _publishState(id,epoch);
    }catch(_){if(epoch==_videoEpoch)await _screenFailure('Capture stopped.');}
  }

  Future<void> stopVideo({bool signal=true,String? failure,bool keepViewer=false})async{
    _screenRenewal?.cancel();
    _screenHealth?.cancel();_retryScreen?.cancel();
    final id=room,host=publishing,announce=_announced;
    final epoch=_videoEpoch=++_nextSession;
    publishing=false;viewing=false;screenStarting=false;_announced=false;
    screenError=failure;
    if(!keepViewer){_viewerWanted=false;screenPaused=false;_screenRetries=0;}
    try{_call('stopScreen');}catch(_){}
    if(_buffer!=null){malloc.free(_buffer!);_buffer=null;}
    changed();
    if(host && _androidCapture)unawaited(channel.invokeMethod<void>('stopScreen').catchError((_ ){}));
    if(signal && announce && id!=null){
      _updates=_updates.then((_)=>api.setSharing(id,{'status':'stopped'})).catchError((_){
        if(epoch==_videoEpoch){screenError='Capture stopped. Could not update the room.';changed();}
      });
      await _updates;
    }
  }
  Uint8List? frame(){
    if(!viewing || screenStarting || screenPaused)return null;
    final buffer=_buffer??=malloc<Uint8>(2000000);
    final length=_read(buffer,2000000);
    if(length==0)return null;
    _screenRetries=0;_silentSeconds=0;
    return Uint8List.fromList(buffer.asTypedList(length));
  }
  void detach(){
    _timer?.cancel();_timer=null;
    if(room==null)return;
    room=null;
    if(_androidCapture)channel.setMethodCallHandler(null);
    stopVoice();if(publishing||viewing||_viewerWanted)unawaited(stopVideo(signal:false));
    try{_call('stop');}catch(_){}
  }
}
