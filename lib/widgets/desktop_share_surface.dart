import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/party_media.dart';
import '../services/screen_feed.dart';

class DesktopShareSurface extends StatefulWidget {
  const DesktopShareSurface({super.key, required this.media});
  final PartyMedia media;
  @override
  State<DesktopShareSurface> createState() => _DesktopShareSurfaceState();
}
class _DesktopShareSurfaceState extends State<DesktopShareSurface> {
  static const channel = MethodChannel('watchto/player');
  late final Timer frames;
  Timer? stats;
  ScreenFeed? feed;
  MemoryImage? image;
  int? texture;
  double ratio = 16/9;
  bool opening = false;
  int generation = 0;
  DateTime retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  String? failure;
  @override
  void initState() {
    super.initState();
    frames = Timer.periodic(const Duration(milliseconds: 4), (_) {
      final bytes = widget.media.frame();
      if (bytes == null) return;
      final unit = ScreenAccessUnit.parse(bytes);
      if (unit == null) {
        if (bytes.length < 2 || bytes[0] != 0xff || bytes[1] != 0xd8) return;
        if (texture != null || feed != null) _reset();
        image?.evict();
        setState(() => image = MemoryImage(bytes));
      } else {
        final nextRatio = unit.width/unit.height;
        if (ratio != nextRatio) setState(() => ratio = nextRatio);
        if (feed == null && !opening && DateTime.now().isAfter(retryAt)) { _open(unit); }
        else { feed?.offer(unit.bytes); }
      }
    });
  }
  Future<void> _open(ScreenAccessUnit unit) async {
    opening = true;
    final epoch = ++generation;
    final stream = ScreenFeed(); feed = stream;
    try {
      await stream.open();
      if (!mounted || epoch != generation) { await stream.close(); return; }
      stream.offer(unit.bytes);
      final id = await channel.invokeMethod<int>('gstOpen', [jsonEncode({
        'uri':stream.uri,'live':true,'screen':true,'bitrate':0,'mode':'auto',
        'control':{'playing':true,'rate':1.0,'volume':0.0,'seek':null},
      }), false]);
      if (!mounted || epoch != generation) { if(id!=null)await channel.invokeMethod<void>('detach',[id]); await stream.close(); return; }
      if (id == null) throw StateError('Screen decoder unavailable');
      setState(() { texture = id; image?.evict(); image = null; failure = null; });
      stats = Timer.periodic(const Duration(seconds:1), (_) async {
        try {
          final values = await channel.invokeListMethod<dynamic>('gstStatus',[id]);
          if (!mounted || epoch != generation || values == null) return;
          final state = jsonDecode(values.first as String) as Map;
          if (state['error'] != null) _reset();
        } catch (_) { if(mounted && epoch == generation) _reset(); }
      });
    } catch (_) {
      if (mounted && epoch == generation) _reset();
    } finally { if (epoch == generation) opening = false; }
  }
  void _reset() {
    generation++;
    opening = false;
    stats?.cancel(); stats = null;
    final old = texture; texture = null;
    feed?.close().ignore(); feed = null;
    if (old != null) channel.invokeMethod<void>('detach', [old]).ignore();
    retryAt = DateTime.now().add(const Duration(milliseconds: 500));
    if (mounted) setState(() => failure = null);
  }
  @override
  void dispose() {
    generation++;
    frames.cancel(); stats?.cancel(); image?.evict(); feed?.close().ignore();
    if (texture != null) channel.invokeMethod<void>('detach',[texture]).ignore();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (failure != null) return Center(child:Text(failure!,style:const TextStyle(color:Colors.white)));
    if (texture != null) return Center(child:AspectRatio(aspectRatio:ratio,child:Texture(textureId:texture!)));
    if (image != null) return Image(image:image!,gaplessPlayback:true,fit:BoxFit.contain,filterQuality:FilterQuality.low);
    return const Center(child:Text('Waiting for screen…',style:TextStyle(color:Colors.white)));
  }
}
