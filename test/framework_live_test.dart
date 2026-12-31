import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/models/models.dart' show VideoItem,Role,ConnectionStatus;

Future<void> until(bool Function() ready,String label)async{
  final elapsed=Stopwatch()..start();
  while(!ready()){
    if(elapsed.elapsed.inSeconds>9)fail('Timed out: $label');
    await Future<void>.delayed(const Duration(milliseconds:40));
  }
}

void main(){
  final binary=File(Platform.environment['WATCHTO_SERVER_BIN'] ?? 'framework/target/debug/watchto-social-framework');
  test('share-first room admits a guest before the first YouTube selection', () async {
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
  test('Flutter room state talks to Rust with two guests',()async{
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
    expect(room.code, matches(RegExp(r'^[A-Fa-f0-9]{16}$')));
    expect(await guest.resolveCode('NGM6AJ'), isNull);
    expect(await guest.resolveCode('https://other.example/r/${room.code}'), isNull);
    expect((await guest.resolveCode(room.code.toLowerCase()))?.id, room.id);
    final preview=await guest.resolveCode('https://watchto.app/r/${room.code}');
    expect((await host.api.roster(room.id))['members'],hasLength(1));
    final joined=await guest.confirmJoin(preview!);guest.openRoom(joined);
    await until(()=>room.participants.length==2 && joined.participants.length==2,'rosters');
    await until(()=>guest.connection==ConnectionStatus.connected,'guest socket');
    await guest.api.reportHealth(joined.id, 'ready');
    expect(joined.host?.name,'Nova');expect(guest.self?.avatarSeed,'orbit2');
    expect((await guest.api.relay(room.id))['port'],greaterThan(0));
    host.sendMessage('Hello 🎉');
    await until(()=>joined.messages.any((item)=>item.text=='Hello 🎉'),'chat');
    final original=joined.messages.firstWhere((item)=>item.text=='Hello 🎉');
    expect(original.showBarrage, isTrue);
    await guest.toggleReaction(original,'🔥');
    expect(guest.reactionFailed, isFalse);
    await until(() => room.messages.any((item) => item.id == original.id), 'chat acknowledgement');
    final sent = room.messages.firstWhere((item) => item.id == original.id);
    await until(() => sent.reactions.containsKey('🔥'), 'reaction after joining');
    await guest.toggleReaction(original, '🔥');
    await until(() => !sent.reactions.containsKey('🔥'), 'reaction removal');
    guest.sendMessage('Nice',replyTo:original);
    await until(()=>room.messages.any((item)=>item.replyTo?.id==original.id),'reply');
    expect(room.messages.where((item)=>item.id==original.id),hasLength(1));
    host.togglePlayback();await until(()=>joined.playing,'play');
    host.seekTo(65);await until(()=>joined.positionSec>=65,'seek');
    if (joined.mediaGeneration > 0) {
      await until(() => joined.shouldPlay && room.shouldPlay, 'scheduled play');
      host.setPlaybackRate(1.5);
      await until(() => joined.rate == 1.5, 'shared speed');
      host.setPlaybackRate(1);
      await until(() => joined.rate == 1, 'normal speed');
      void buffering(bool value) => guest.reportBuffer(
        joined,
        revision: guest.sourceRevision,
        buffered: Duration.zero,
        buffering: value,
        percentage: 0,
      );
      buffering(true);
      await until(() => room.pausedForPeer && joined.pausedForPeer, 'stall grace');
      expect(room.wantsPlay, isTrue);
      expect(room.shouldPlay, isFalse);
      buffering(false);
      await until(() => room.shouldPlay && joined.shouldPlay, 'stall recovery');
      expect(guest.connection, ConnectionStatus.connected);
    }
    host.changeVideo(const VideoItem(id:'zzzzzzzzzzz',title:'Two',channel:'Video',durationSec:100,posterSeed:'moon'));
    await until(()=>joined.video.id=='zzzzzzzzzzz','change video');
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
