import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/models/reaction_catalog.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/models/models.dart' show VideoItem,Role,ConnectionStatus,VoiceState;

Future<void> until(bool Function() ready,String label)async{
  final elapsed=Stopwatch()..start();
  while(!ready()){
    if(elapsed.elapsed.inSeconds>9)fail('Timed out: $label');
    await Future<void>.delayed(const Duration(milliseconds:40));
  }
}

void main(){
  final binary=File(Platform.environment['WATCHTO_SERVER_BIN'] ?? 'framework/target/debug/watchto-social-framework');
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    test('$platform share-first room admits a guest before the first YouTube selection', () async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final root = await Directory.systemTemp.createTemp('share-first');
      addTearDown(() => root.delete(recursive: true));
      final server = await Process.start(binary.absolute.path, [], environment: {
        'WATCHTO_FRAMEWORK_ADDR': '127.0.0.1:0',
        'WATCHTO_DATA_DIR': root.path,
        'WATCHTO_VOICE_ADDR': '127.0.0.1:0',
        'WATCHTO_MOQ_URL': 'moql://127.0.0.1:4443',
      });
      addTearDown(() async {
        server.kill();
        await server.exitCode;
      });
      final line = await server.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
      final url = 'http://${line.split(' ').last}';
      final host = AppState(client: FrameworkClient(baseUrl: url));
      final guest = AppState(client: FrameworkClient(baseUrl: url));
      addTearDown(host.dispose);
      addTearDown(guest.dispose);
      host.setDisplayName('Nova');
      guest.setDisplayName('Luna');
      await until(() => host.identity != null && guest.identity != null, 'identity');
      final room = await host.createRoom(
        video: const VideoItem(id: '', title: 'Screen share', channel: '', durationSec: 0, posterSeed: 'screen'),
        name: 'Screen share', isPublic: false, locked: false, allowVoice: true,
      );
      host.openRoom(room);
      final preview = await guest.resolveCode(room.code);
      final joined = await guest.confirmJoin(preview!);
      guest.openRoom(joined);
      await until(() => room.participants.length == 2 && joined.participants.length == 2, 'rosters');
      expect((await guest.api.playback(room.id)).videoId, isNull);
      expect(joined.video.id, isEmpty);
      expect(joined.video.fromYouTube, isFalse);
      expect((await host.api.screen(room.id))['publisher'], isTrue);
      expect((await guest.api.screen(room.id))['publisher'], isFalse);
      host.changeVideo(const VideoItem(id: 'abcdefghijk', title: 'First', channel: 'Test', durationSec: 120, posterSeed: 'first', fromYouTube: true));
      await until(() => joined.video.id == 'abcdefghijk', 'first video');
      expect(joined.video.fromYouTube, isTrue);
      expect(joined.playbackRevision, 1);
    }, skip: !binary.existsSync());
  test('$platform code, link and friend invites join a live Rust room',()async{
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final root=await Directory.systemTemp.createTemp('watchto-live');
    final process=await Process.start(binary.absolute.path,[],environment:{'WATCHTO_FRAMEWORK_ADDR':'127.0.0.1:0','WATCHTO_DATA_DIR':root.path,'WATCHTO_VOICE_ADDR':'127.0.0.1:0'});
    addTearDown(()async{process.kill();await process.exitCode;await root.delete(recursive:true);});
    final line=await process.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    final url='http://${line.split(' ').last}';
    final host=AppState(client:FrameworkClient(baseUrl:url));
    final guest=AppState(client:FrameworkClient(baseUrl:url));
    addTearDown(host.dispose);addTearDown(guest.dispose);
    host.setDisplayName('Nova',avatar:'orbit1');guest.setDisplayName('Luna',avatar:'orbit2');
    await until(()=>host.identity!=null&&guest.identity!=null,'identity');
    final request=await host.api.requestFriend(guest.identity!.friendCode);
    await guest.api.resolveFriend(request.id,'accepted');
    expect((await host.api.contacts()).single['display_name'],'Luna');
    host.watchAlone(const VideoItem(id:'abcdefghijk',title:'One',channel:'Video',durationSec:240,posterSeed:'orbit'));
    final solo = host.activeRoom!;
    solo.positionSec = 32;
    solo.quality = '720p';
    final revision = host.sourceRevision;
    await Future.wait([host.startWatchParty(), host.startWatchParty()]);
    final room = host.activeRoom!;
    expect(host.solo, isFalse);
    expect(host.sourceRevision, revision);
    expect(room.quality, '720p');
    expect(room.positionSec, greaterThanOrEqualTo(32));
    expect(room.playing, isTrue);
    host.togglePlayback();
    await until(()=>host.connection==ConnectionStatus.connected,'host socket');
    expect((await guest.resolveCode(room.code.toLowerCase()))?.id, room.id);
    expect(room.code, matches(RegExp(r'^[0-9a-fA-F]{16}$')));
    expect(await guest.resolveCode(room.code.substring(0, 6)), isNull);
    expect(await guest.resolveCode('not-a-room'), isNull);
    expect(await guest.resolveCode('https://unrelated.example/r/${room.code}'), isNull);
    expect(await guest.resolveCode('0000000000000000'), isNull);
    final preview=await guest.resolveCode('https://watchto.app/r/${room.code}');
    expect((await host.api.roster(room.id))['members'],hasLength(1));
    final invited = AppState(client: FrameworkClient(baseUrl: url));
    addTearDown(invited.dispose);
    invited.setDisplayName('Orion', avatar: 'orbit3');
    await until(() => invited.identity != null, 'invited identity');
    final friendship = await host.api.requestFriend(invited.identity!.friendCode);
    await invited.api.resolveFriend(friendship.id, 'accepted');
    await host.api.inviteFriend(room.id, invited.identity!.id);
    await invited.refreshNotifications();
    expect(invited.notifications, 1);
    final feed = await invited.api.notifications();
    final invite = (feed['room_invites'] as List).single as Map;
    expect(invite['room_id'], room.id);
    final inviteId = invite['id'] as String;
    Matcher rejected(int status) => throwsA(
      isA<ApiException>().having((error) => error.status, 'status', status),
    );
    await expectLater(host.api.acceptInvite(inviteId), rejected(403));
    final admitted = await invited.admitted(await invited.api.acceptInvite(inviteId));
    expect(admitted.id, room.id);
    expect(admitted.video.id, room.video.id);
    await expectLater(invited.api.acceptInvite(inviteId), rejected(404));
    await invited.refreshNotifications();
    expect(invited.notifications, 0);
    expect((await host.api.roster(room.id))['members'], hasLength(2));
    await invited.api.leaveRoom(room.id);
    await until(() => room.participants.length == 1, 'invitee left');
    final joined=await guest.confirmJoin(preview!);guest.openRoom(joined);
    await until(()=>room.participants.length==2 && joined.participants.length==2,'rosters');
    expect(joined.host?.name,'Nova');expect(guest.self?.avatarSeed,'orbit2');
    expect((await guest.api.relay(room.id))['port'],greaterThan(0));
    final peerId = guest.identity!.id;
    await guest.api.voice(room.id, false, true);
    await until(() => room.participants.any((peer) => peer.id == peerId && peer.voiceState == VoiceState.live && peer.speaking), 'remote mic speaking');
    await guest.api.voice(room.id, true, false);
    await until(() => room.participants.any((peer) => peer.id == peerId && peer.voiceState == VoiceState.muted && !peer.speaking), 'remote mic muted');
    host.sendMessage('Hello 🎉');
    await until(()=>joined.messages.any((item)=>item.text=='Hello 🎉'),'chat');
    final original=joined.messages.firstWhere((item)=>item.text=='Hello 🎉');
    final symbols = reactionPacks.values.expand((pack) => pack.split(' ')).toSet();
    expect(symbols, hasLength(83));
    for (final symbol in symbols) {
      await guest.toggleReaction(original, symbol);
    }
    final hostOriginal = room.messages.firstWhere((message) => message.id == original.id);
    await until(() => hostOriginal.reactions.length == 83, 'all cross-theme reactions');
    await guest.toggleReaction(original, '❤');
    await until(() => !hostOriginal.reactions.containsKey('❤️'), 'remove heart via alias');
    guest.sendMessage('Nice',replyTo:original);
    await until(()=>room.messages.any((item)=>item.replyTo?.id==original.id),'reply');
    expect(room.messages.where((item)=>item.id==original.id),hasLength(1));
    host.togglePlayback();await until(()=>joined.playing,'play');
    await until(()=>room.shouldPlay && joined.shouldPlay,'scheduled start');
    host.setPlaybackRate(1.5);
    await until(()=>joined.rate==1.5,'shared playback rate');
    host.togglePlayback();
    await until(()=>!joined.playing,'pause before precision check');
    host.reportPosition(room, 42789, advancing:false);
    host.setPlaybackRate(1.25);
    await until(()=>joined.rate==1.25 && joined.positionMs==42789,'millisecond position');
    expect((await guest.api.playback(room.id)).mediaGeneration,1);
    host.togglePlayback();await until(()=>joined.playing,'resume');
    host.seekTo(65);
    expect(room.scheduled, isTrue);
    await until(()=>joined.positionSec>=65,'seek');
    await until(()=>room.shouldPlay && joined.shouldPlay,'scheduled seek resumes');
    await host.api.setSharing(room.id,{'status':'live','width':1920,'height':1080});
    await until(()=>joined.sharing=='live' && !joined.playing && !room.playing,'screen pauses playback');
    final frozen=await host.api.playback(room.id);
    await host.api.setSharing(room.id,{'status':'paused','width':1080,'height':1920});
    await until(()=>joined.sharing=='paused','share paused');
    expect((await guest.api.playback(room.id)).positionMs,frozen.positionMs);
    await host.api.setSharing(room.id,{'status':'stopped'});
    await until(()=>joined.sharing=='stopped' && joined.playing && room.playing,'return to video');
    host.changeVideo(const VideoItem(id:'zzzzzzzzzzz',title:'Two',channel:'Video',durationSec:100,posterSeed:'moon'));
    await until(()=>joined.video.id=='zzzzzzzzzzz','change video');
    expect(joined.mediaGeneration,2);
    await host.moderate(guest.identity!.id,'promote');
    await until(()=>guest.self?.role==Role.leader,'leader');
    await host.moderate(guest.identity!.id,'mute');
    await until(()=>guest.self?.blocked==true,'mute');
    await host.moderate(guest.identity!.id,'transfer');
    await until(()=>guest.isHost&&!host.isHost,'transfer');
    await guest.moderate(host.identity!.id,'remove');
    await until(()=>host.activeRoom==null,'kick');
    guest.leaveRoom();
  },skip:!binary.existsSync());
  }
}
