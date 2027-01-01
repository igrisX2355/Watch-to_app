import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/services/party_media.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';

class _Relay extends FrameworkClient {
  _Relay() : super(baseUrl: 'https://fixture.invalid');
  bool publisher = true, ready = true, offline = false;
  int requests = 0;
  Completer<void>? gate;
  final updates = <Map<String, dynamic>>[];
  final commands = <String>[];
  Map<String, dynamic>? controls;
  final muteStates = <bool>[];
  final deviceStatus = <String, dynamic>{};
  List<int>? size = [1920, 1080];

  @override
  Future<Map<String,dynamic>> relay(String room) async => {'publisher': true};

  @override
  Future<void> voice(String room, bool muted, bool speaking) async {
    muteStates.add(muted);
  }

  @override
  Future<Map<String, dynamic>> screen(String room) async {
    requests++;
    await gate?.future;
    if (offline) throw const ApiException(404, 'No relay');
    return {'publisher': publisher};
  }

  @override
  Future<void> setSharing(String roomId, Map<String, dynamic> sharing) async {
    updates.add(sharing);
  }

  Map<String, dynamic> command(String action, Map<String, dynamic> fields) {
    commands.add(action);
    if (action == 'controls') controls = fields;
    return {'ok': true, 'screen': ready, 'size': size, ...deviceStatus};
  }

  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => const Stream.empty();

  @override
  Future<List<ServerChat>> chatHistory(String roomId) async => [];

  @override
  Future<GuestIdentity> createGuest({required String displayName, required String avatar}) async {
    restoreToken('fixture');
    return GuestIdentity(id:'you',displayName:displayName,avatar:avatar,friendCode:'test');
  }

  @override
  Future<Map<String,dynamic>> notifications() async => {};
}

void main() {
  late _Relay relay;
  late PartyMedia media;

  void setup() {
    relay = _Relay();
    media = PartyMedia(relay, () {}, nativeCommand: relay.command, androidCapture: false)
      ..attach('room');
    addTearDown(() {
      media.detach();
      relay.dispose();
    });
  }

  testWidgets('Windows endpoints switch independently without reconnect or unmute', (tester) async {
    setup();
    await media.joinVoice();
    media.selectDevice(microphone: true, name: 'Headset');
    expect(relay.controls!['mic'], false);
    await media.toggleMic();
    media.selectDevice(microphone: false, name: 'Speakers');
    expect(relay.controls!['input'], 'Headset');
    expect(relay.controls!['output'], 'Speakers');
    expect(relay.controls!['speaker'], true);
    expect(relay.controls!['mic'], true);
    media.selectDevice(microphone: true, name: null);
    expect(relay.controls!['input'], isNull);
    expect(relay.commands.where((action) => action == 'voice'), hasLength(1));
    expect(relay.commands, isNot(contains('stopScreen')));
  });

  testWidgets('device retries preserve voice transport and sharing', (tester) async {
    setup();
    relay.deviceStatus.addAll({'connected': true, 'rtt': 12, 'levels': <String, double>{}});
    await media.joinVoice();
    await media.toggleMic();
    relay.deviceStatus['inputMissing'] = true;
    await tester.pump(const Duration(milliseconds: 210));
    expect(media.status, 'Reconnecting microphone…');
    expect(media.connected, isTrue);
    relay.deviceStatus['inputMissing'] = false;
    relay.deviceStatus['outputMissing'] = true;
    await tester.pump(const Duration(milliseconds: 210));
    expect(media.status, 'Reconnecting speaker…');
    relay.deviceStatus['outputMissing'] = false;
    await tester.pump(const Duration(milliseconds: 210));
    expect(media.status, 'QUIC voice');
    expect(relay.commands.where((command) => command == 'voice'), hasLength(1));
    expect(relay.commands, isNot(contains('stopScreen')));
  });

  testWidgets('route, mute and leave notification actions do not stop a share', (tester) async {
    setup();
    media.detach();
    media = PartyMedia(relay, () {}, nativeCommand: relay.command, androidCapture:true)..attach('room');
    final messenger=tester.binding.defaultBinaryMessenger;
    final actions=<MethodCall>[];
    messenger.setMockMethodCallHandler(PartyMedia.channel,(call)async{
      actions.add(call);
      if(call.method=='mic' || call.method=='share')return true;
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(PartyMedia.channel,null));
    Future<void> emit(String name,Object data)async{
      await messenger.handlePlatformMessage(PartyMedia.channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(name,data)),(_){ });
    }
    await media.video(true);
    await media.toggleMic();
    expect(media.mic,isTrue);
    expect(media.speaker,isTrue);
    await emit('routes',{'routes':['Auto','Speaker','Bluetooth'],'selected':'Auto'});
    await media.selectRoute('Bluetooth');
    expect(actions.last.method,'route');
    expect(actions.last.arguments,'Bluetooth');
    await emit('voiceControl','mute');
    expect(media.mic,isFalse);
    expect(media.voiceJoined,isTrue);
    await emit('voiceControl','leave');
    expect(media.voiceJoined,isFalse);
    expect(relay.muteStates.last,isTrue);
    expect(media.publishing,isTrue);
    await media.stopVideo();
  });

  testWidgets('leaving voice while permission is pending cancels unmute', (tester) async {
    setup();
    media.detach();
    media = PartyMedia(relay, () {}, nativeCommand:relay.command, androidCapture:true)..attach('room');
    final messenger=tester.binding.defaultBinaryMessenger;
    final permission=Completer<bool>();
    messenger.setMockMethodCallHandler(PartyMedia.channel,(call)async{
      if(call.method=='mic')return permission.future;
      return null;
    });
    addTearDown(()=>messenger.setMockMethodCallHandler(PartyMedia.channel,null));
    final opening=media.toggleMic();
    await tester.pump();
    media.stopVoice();
    permission.complete(true);
    await opening;
    expect(media.mic,isFalse);
    expect(relay.muteStates,isNot(contains(false)));
  });

  testWidgets('duplicate start and cancelled grants never capture', (tester) async {
    setup();
    relay.gate = Completer<void>();
    final first = media.video(true);
    await media.video(true);
    expect(relay.requests, 1);
    await media.stopVideo();
    relay.gate!.complete();
    await first;
    expect(relay.commands, isNot(contains('screen')));
    expect(relay.updates, isEmpty);
    expect(media.publishing, isFalse);
  });

  testWidgets('ready frame gates live, rotation and heartbeat preserve pause', (tester) async {
    setup();
    relay.ready = false;
    final start = media.video(true);
    await tester.pump();
    expect(relay.updates, isEmpty);
    relay.ready = true;
    await tester.pump(const Duration(milliseconds: 200));
    await start;
    expect(relay.updates.single['status'], 'live');
    await media.sharing(true);
    relay.size = [1080, 1920];
    await tester.pump(const Duration(seconds: 12));
    expect(relay.updates.last, {'status':'paused','width':1080,'height':1920});
    expect(relay.updates.skip(1).every((update)=>update['status']=='paused'), isTrue);
    await media.sharing(false);
    expect(relay.updates.last['status'], 'live');
    media.error = 'Voice error';
    relay.ready = false;
    await tester.pump(const Duration(seconds: 1));
    expect(relay.updates.last['status'], 'stopped');
    expect(media.publishing, isFalse);
    expect(media.error, 'Voice error');
    expect(media.screenError, isNotNull);
    expect(relay.commands, isNot(contains('stopVoice')));
  });

  testWidgets('Android denial and stale permission after transfer cannot go live', (tester) async {
    setup();
    media.detach();
    media = PartyMedia(relay, () {}, nativeCommand: relay.command, androidCapture: true)
      ..attach('room');
    final messenger = tester.binding.defaultBinaryMessenger;
    final approval = Completer<bool>();
    var deny = true;
    messenger.setMockMethodCallHandler(PartyMedia.channel, (call) async {
      if (call.method == 'share') return deny ? false : await approval.future;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(PartyMedia.channel, null));
    await media.video(true);
    expect(media.publishing, isFalse);
    deny = false;
    final start = media.video(true);
    await tester.pump();
    media.reconcileScreen(host: false, status: 'stopped');
    approval.complete(true);
    await start;
    expect(relay.updates, isEmpty);
    expect(media.publishing, isFalse);
  });

  testWidgets('Android resize keeps pause and ignores callbacks from an old projection', (tester) async {
    setup();
    relay.size=null;
    media.detach();
    media = PartyMedia(relay, () {}, nativeCommand: relay.command, androidCapture: true)
      ..attach('room');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PartyMedia.channel, (call) async => call.method=='share'?true:null);
    addTearDown(() => messenger.setMockMethodCallHandler(PartyMedia.channel, null));
    Future<void> projection(int session,List<int>? size) async {
      final event = MethodCall('projection',{'session':session,'size':size});
      await messenger.handlePlatformMessage(PartyMedia.channel.name,
          const StandardMethodCodec().encodeMethodCall(event),(_){ });
    }
    final start=media.video(true);
    await tester.pump();
    final session=media.screenSession;
    await projection(session,[1080,1920]);
    await tester.pump(const Duration(milliseconds:200));
    await start;
    await media.sharing(true);
    await projection(session,[1920,1080]);
    await projection(session-1,null);
    expect(media.publishing,isTrue);
    expect(relay.updates.last,{'status':'paused','width':1920,'height':1080});
    await projection(session,null);
    expect(media.publishing,isFalse);
    expect(relay.updates.last['status'],'stopped');
  });

  testWidgets('ended native viewer retries without stopping voice', (tester) async {
    setup();
    relay.publisher = false;
    relay.deviceStatus['nativeRenewal'] = true;
    await media.video(false);
    expect(media.viewing, isTrue);
    relay.deviceStatus['screenEnded'] = true;
    await tester.pump(const Duration(seconds: 1));
    expect(media.viewing, isFalse);
    relay.deviceStatus['screenEnded'] = false;
    await tester.pump(const Duration(seconds: 1));
    expect(relay.requests, 2);
    expect(media.viewing, isTrue);
    expect(relay.commands, isNot(contains('stopVoice')));
  });

  testWidgets('silent viewer reconnects and cannot retry into another room', (tester) async {
    setup();
    relay.publisher=false;
    media.reconcileScreen(host:false,status:'live');
    await tester.pump();
    await tester.pump(const Duration(seconds:8));
    expect(media.screenError,isNotNull);
    await tester.pump(const Duration(seconds:1));
    expect(relay.requests,2);
    await tester.pump(const Duration(seconds:8));
    media.attach('new-room');
    await tester.pump(const Duration(seconds:5));
    expect(relay.requests,2);
    expect(media.viewing,isFalse);
  });

  testWidgets('viewer retries are bounded across roster repeats and stop on transfer', (tester) async {
    setup();
    relay.publisher = false;
    relay.offline = true;
    void roster() => media.reconcileScreen(host:false,status:'live');
    roster();
    roster();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 2));
    roster();
    await tester.pump(const Duration(seconds: 5));
    expect(relay.requests, 3);
    expect(media.screenError, contains('unavailable'));
    relay.offline = false;
    await media.retryScreen();
    expect(media.viewing, isTrue);
    media.reconcileScreen(host:false,status:'paused');
    expect(media.screenPaused, isTrue);
    media.reconcileScreen(host:true,status:'stopped');
    expect(media.viewing, isFalse);
    expect(relay.updates, isEmpty);
  });

  for (final theme in ['light','dark','night']) {
    testWidgets('$theme room menu offers sharing only to the host', (tester) async {
      setup();
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = theme=='light'?const Size(360,740):const Size(800,600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final state = AppState(client: relay);
      addTearDown(state.dispose);
      state.setDisplayName('Guest');
      await tester.pump();
      state.appearance.update(experience: theme=='night'?UiExperience.soulNight:UiExperience.classic);
      final room = MockService().featuredRoom()..playing=false;
      state.openRoom(room);
      await tester.pumpWidget(AppScope(state:state,child:AppearanceScope(
        appearance:state.appearance,
        child:MaterialApp(theme:theme=='night'?AppTheme.soulNight():theme=='dark'?AppTheme.dark():AppTheme.light(),home:const RoomScreen()),
      )));
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
      await settle();
      await tester.tap(find.byTooltip('More'));
      await settle();
      expect(find.text('Share screen'), findsNothing);
      await tester.tapAt(const Offset(5,5));
      await settle();
      room.hostId='you';
      state.setDisplayName('Host');
      await settle();
      await tester.tap(find.byTooltip('More'));
      await settle();
      expect(find.text('Share screen'), findsOneWidget);
      await tester.tap(find.text('Share screen'));
      await settle();
      expect(find.text('Share your screen?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle();
      expect(relay.requests, 0);
    });
  }
}
