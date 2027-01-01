import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../soul_night/appearance.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/prism_social_activity.dart' show LivingChange;
import '../state/app_state.dart';
import '../theme/tokens.dart';
import 'chat_panel.dart';
import 'glass_surface.dart';
import 'people_panel.dart';
import 'voice_panel.dart';
import 'room_settings_sheet.dart';
import 'social_sheet.dart';

Future<void> startScreen(BuildContext context,AppState state)async{
  final room = state.activeRoom;
  if (room == null || !state.isHost) return;
  final consent = await showDialog<bool>(
    context: context,
    animationStyle: context.appearance?.living == true && context.prismStill
        ? AnimationStyle.noAnimation
        : null,
    builder: (context) => LivingOverlay(
      child: AlertDialog(
        title: const Text('Share your screen?'),
        content: const Text('Everyone in this room can see your screen, including notifications. On Windows, the entire primary display is shared.'),
        actions: [
          LivingControl(child: TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel'))),
          LivingControl(child: FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Share screen'))),
        ],
      ),
    ),
  );
  if(consent!=true || !context.mounted || !state.isHost || room != state.activeRoom)return;
  await state.media.video(true);
  if(context.mounted && state.media.error!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(state.media.error!)));
}

Future<void> showRoomPanel(BuildContext context,Widget child)=>showModalBottomSheet<void>(context:context,backgroundColor:Colors.transparent,isScrollControlled:true,useSafeArea:true,sheetAnimationStyle:context.sheetMotion,builder:(context)=>Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),child:FractionallySizedBox(heightFactor:.82,child:GlassSurface(tier:GlassTier.thick,radius:BorderRadius.circular(Radii.xl),padding:const EdgeInsets.only(top:10),child:child))));

class ShareStage extends StatefulWidget {
  const ShareStage({super.key,required this.room,required this.fullscreen,required this.toggleFullscreen});
  final Room room;
  final bool fullscreen;
  final VoidCallback toggleFullscreen;
  @override
  State<ShareStage> createState()=>_ShareStageState();
}
class _ShareStageState extends State<ShareStage>{
  Timer? hide,frames;
  bool visible=true;
  StreamSubscription<String>? reactions;
  final bubbles=<int,String>{};
  int sequence=0;
  Uint8List? image;
  late AppState app;
  bool _clean=false;
  bool _accessible = false;
  @override
  void didUpdateWidget(ShareStage oldWidget){
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room != widget.room || widget.room.sharing != 'live') image = null;
    if(oldWidget.room != widget.room || _clean && widget.fullscreen) bubbles.clear();
  }
  @override
  void didChangeDependencies(){
    super.didChangeDependencies();app=AppScope.of(context);
    _clean=context.soulNight;
    final accessible = MediaQuery.accessibleNavigationOf(context);
    if (_accessible != accessible) {
      _accessible = accessible;
      visible = true;
      hide?.cancel();
      hide = null;
    }
    if(_clean && widget.fullscreen) bubbles.clear();
    reactions??=app.floating.stream.listen((emoji){
      if(!mounted||(_clean && widget.fullscreen)||bubbles.length>=5)return;
      final id=sequence++;
      setState(()=>bubbles[id]=emoji);
    });
    frames??=Timer.periodic(const Duration(milliseconds:80),(_){
      if(widget.room.sharing!='live' || app.media.screenTexture!=null)return;
      final next=app.media.frame();
      if(next!=null && mounted)setState(()=>image=next);
    });
    if(hide==null)wake();
  }
  void wake(){
    if(!visible)setState(()=>visible=true);
    if (_accessible) return;
    hide?.cancel();hide=Timer(const Duration(seconds:4),(){if(mounted)setState(()=>visible=false);});
  }
  @override
  void dispose(){hide?.cancel();frames?.cancel();reactions?.cancel();super.dispose();}
  @override
  Widget build(BuildContext context){
    final room=widget.room;
    final paused=room.sharing=='paused';
    final media=app.media;
    final landscape=MediaQuery.orientationOf(context)==Orientation.landscape;
    Widget button(IconData icon, String label, VoidCallback action) => LivingControl(
      child: IconButton(
        style: IconButton.styleFrom(minimumSize: const Size.square(48)),
        tooltip: label,
        onPressed: () { wake(); action(); },
        icon: LivingChange(value: icon, child: Icon(icon, color: Colors.white)),
      ),
    );
    final controls=[
      button(Icons.chat_bubble_outline,'Chat',()=>showRoomPanel(context,ChatPanel(room:room))),
      button(media.mic?Icons.mic:Icons.mic_off,'Microphone',app.toggleSelfMute),
      button(media.speaker?Icons.volume_up:Icons.volume_off,'Speaker',app.toggleSelfDeafen),
      button(Icons.people_outline,'People',()=>showRoomPanel(context,PeoplePanel(room:room))),
      button(Icons.add_reaction_outlined, 'React', () => showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: context.sheetMotion,
        builder: (sheet) => LivingOverlay(child: SafeArea(child: Wrap(children: [
          for (final (index, emoji) in const ['🔥','❤️','😂','👏','👍','😮','🎉'].indexed)
            LivingEntry(index: index, child: LivingControl(child: TextButton(
              onPressed: () { Navigator.pop(sheet); app.floatEmoji(emoji); },
              child: Text(emoji, style: const TextStyle(fontSize: 26)),
            ))),
        ]))),
      )),
      button(Icons.headset,'Voice settings',()=>showRoomPanel(context,VoicePanel(room:room))),
      button(Icons.settings_outlined,'Room settings',()=>showRoomSettings(context,room)),
      button(widget.fullscreen?Icons.fullscreen_exit:Icons.fullscreen,'Fullscreen',widget.toggleFullscreen),
      if(app.isHost)...[
        button(paused?Icons.play_arrow:Icons.pause,paused?'Resume sharing':'Pause sharing',()=>media.sharing(!paused)),
        button(Icons.stop_screen_share,'Stop sharing',media.stopVideo),
        button(Icons.person_add_alt,'Invite friends',()=>showFriends(context)),
      ],
      button(Icons.logout,app.isHost?'Close room':'Leave room',(){app.leaveRoom();Navigator.pop(context);}),
    ];
    return MouseRegion(onHover:(_)=>wake(),child:GestureDetector(behavior:HitTestBehavior.opaque,onTap:wake,child:ColoredBox(color:Colors.black,child:Stack(fit:StackFit.expand,children:[
      if(!paused && media.screenTexture!=null)Center(child:AspectRatio(aspectRatio:media.screenAspectRatio,child:Texture(textureId:media.screenTexture!))),
      if(!paused && media.screenTexture==null && image!=null)Image.memory(image!,gaplessPlayback:true,fit:BoxFit.contain,filterQuality:FilterQuality.low,errorBuilder:(_,_,_)=>const Center(child:Text('Waiting for next frame…'))),
      if((image==null && media.screenTexture==null)||paused)Center(child:GlassSurface(tier:GlassTier.cinema,padding:const EdgeInsets.all(16),child:Text(paused?'Sharing paused':app.isHost?'Sharing your screen':media.error??'Waiting for screen…',style:const TextStyle(color:Colors.white)))),
      for(final entry in bubbles.entries) IgnorePointer(
        key: ValueKey(entry.key),
        child: _SharedReaction(
          id: entry.key,
          symbol: entry.value,
          still: context.appearance?.living == true && context.prismStill,
          done: () { if (mounted) setState(() => bubbles.remove(entry.key)); },
        ),
      ),
      SafeArea(child: Align(
        alignment: landscape ? Alignment.centerRight : Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: ExcludeFocus(excluding: !visible, child: IgnorePointer(
            ignoring: !visible,
            child: AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: context.motion(WtMotion.arrival),
              child: LivingChrome(child: GlassSurface(
                tier: GlassTier.cinema,
                radius: BorderRadius.circular(Radii.composer),
                child: SingleChildScrollView(
                  scrollDirection: landscape ? Axis.vertical : Axis.horizontal,
                  child: Flex(
                    mainAxisSize: MainAxisSize.min,
                    direction: landscape ? Axis.vertical : Axis.horizontal,
                    children: controls,
                  ),
                ),
              )),
            ),
          )),
        ),
      )),
    ]))));
  }
}

class _SharedReaction extends StatelessWidget {
  const _SharedReaction({required this.id, required this.symbol, required this.still, required this.done});
  final int id;
  final String symbol;
  final bool still;
  final VoidCallback done;

  @override
  Widget build(BuildContext context) {
    final icon = Text(symbol, style: const TextStyle(fontSize: 38));
    final horizontal = -.7 + (id % 5) * .34;
    if (still) {
      return _StillReaction(done: done, child: Align(alignment: Alignment(horizontal, .38), child: icon));
    }
    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 1800),
      tween: Tween(begin: 0, end: 1),
      onEnd: done,
      builder: (_, progress, child) => Align(
        alignment: Alignment(horizontal, .68 - progress),
        child: Opacity(opacity: 1 - progress, child: child),
      ),
      child: icon,
    );
  }
}

class _StillReaction extends StatefulWidget {
  const _StillReaction({required this.done, required this.child});
  final VoidCallback done;
  final Widget child;
  @override
  State<_StillReaction> createState() => _StillReactionState();
}

class _StillReactionState extends State<_StillReaction> {
  late final Timer _expiry;

  @override
  void initState() {
    super.initState();
    _expiry = Timer(const Duration(milliseconds: 1800), widget.done);
  }

  @override
  void dispose() {
    _expiry.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
