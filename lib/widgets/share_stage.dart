import 'dart:async';
import 'dart:io';
import 'desktop_share_surface.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/reaction_catalog.dart';
import '../services/party_media.dart';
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
  if(!state.canShareScreen)return;
  final room=state.activeRoom;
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
  if(consent!=true || !context.mounted || !state.canShareScreen || room!=state.activeRoom)return;
  await state.media.video(true);
  if(context.mounted && room==state.activeRoom && state.media.screenError!=null)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(state.media.screenError!)));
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
  Timer? hide;
  bool visible=true;
  StreamSubscription<String>? reactions;
  final bubbles=<int,String>{};
  int sequence=0;
  late AppState app;
  bool _clean=false;
  bool _accessible = false;
  @override
  void didUpdateWidget(ShareStage oldWidget){
    super.didUpdateWidget(oldWidget);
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
    if(hide==null)wake();
  }
  Future<void> _react() async {
    final room = widget.room;
    final choice = await showModalBottomSheet<String>(
      context: context,
      sheetAnimationStyle: context.sheetMotion,
      builder: (sheet) => LivingOverlay(child: SafeArea(child: Wrap(children: [
        for (final (index, emoji) in quickReactions.indexed)
          LivingEntry(index: index, child: LivingControl(child: TextButton(
            onPressed: () => Navigator.pop(sheet, emoji),
            child: Text(emoji, style: const TextStyle(fontSize: 26)),
          ))),
        LivingControl(child: TextButton(onPressed: () => Navigator.pop(sheet, 'more'), child: const Text('More'))),
      ]))),
    );
    if (!mounted || choice == null || room != app.activeRoom) return;
    if (choice == 'more') {
      await showReactions(context, floating: true);
    } else {
      await app.floatEmoji(choice);
    }
  }

  void wake(){
    if(!visible)setState(()=>visible=true);
    if (_accessible) return;
    hide?.cancel();hide=Timer(const Duration(seconds:4),(){if(mounted)setState(()=>visible=false);});
  }
  @override
  void dispose(){hide?.cancel();reactions?.cancel();super.dispose();}
  @override
  Widget build(BuildContext context){
    final room=widget.room;
    final paused=room.sharing=='paused';
    final media=app.media;
    final showFrames=!app.isHost && !paused && media.viewing && !media.screenStarting;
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
      if(app.isHost)...[
        button(Icons.stop_screen_share,'Stop sharing',app.stopScreenShare),
        if(media.publishing)button(paused?Icons.play_arrow:Icons.pause,paused?'Resume sharing':'Pause sharing',()=>media.sharing(!paused)),
      ],
      button(Icons.chat_bubble_outline,'Chat',()=>showRoomPanel(context,ChatPanel(room:room))),
      button(media.mic?Icons.mic:Icons.mic_off,'Microphone',app.toggleSelfMute),
      button(media.speaker?Icons.volume_up:Icons.volume_off,'Speaker',app.toggleSelfDeafen),
      button(Icons.people_outline,'People',()=>showRoomPanel(context,PeoplePanel(room:room))),
      button(Icons.add_reaction_outlined,'React',_react),
      button(Icons.headset,'Voice settings',()=>showRoomPanel(context,VoicePanel(room:room))),
      button(Icons.settings_outlined,'Room settings',()=>showRoomSettings(context,room)),
      button(widget.fullscreen?Icons.fullscreen_exit:Icons.fullscreen,'Fullscreen',widget.toggleFullscreen),
      if(app.isHost)...[
        button(Icons.person_add_alt,'Invite friends',()=>showFriends(context)),
      ],
      button(Icons.logout,app.isHost?'Close room':'Leave room',(){app.leaveRoom();Navigator.pop(context);}),
    ];
    return MouseRegion(onHover:(_)=>wake(),child:GestureDetector(behavior:HitTestBehavior.opaque,onTap:wake,child:ColoredBox(color:Colors.black,child:Stack(fit:StackFit.expand,children:[
      if(showFrames)RepaintBoundary(child:Platform.isWindows ? DesktopShareSurface(key:ValueKey(media.screenSession),media:media) : _ScreenFrames(key:ValueKey(media.screenSession),media:media))
      else Center(child:GlassSurface(tier:GlassTier.cinema,padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(media.screenError??(paused?'Sharing paused':app.isHost?(media.publishing?'Sharing your screen':'Screen capture ended'):'Waiting for screen…'),style:const TextStyle(color:Colors.white)),
        if(!app.isHost && media.screenError!=null)LivingChrome(child:LivingControl(child:TextButton(onPressed:media.retryScreen,child:const Text('Retry')))),
        if(app.isHost && !media.publishing)LivingChrome(child:LivingControl(child:TextButton(onPressed:app.stopScreenShare,child:const Text('Return to video')))),
      ]))),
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

class _ScreenFrames extends StatefulWidget {
  const _ScreenFrames({super.key,required this.media});
  final PartyMedia media;

  @override
  State<_ScreenFrames> createState()=>_ScreenFramesState();
}

class _ScreenFramesState extends State<_ScreenFrames> {
  MemoryImage? image;
  late final Timer frames;

  @override
  void initState(){
    super.initState();
    frames=Timer.periodic(const Duration(milliseconds:100),(_){
      final bytes=widget.media.frame();
      if(bytes==null)return;
      image?.evict();
      setState(()=>image=MemoryImage(bytes));
    });
  }

  @override
  void dispose(){
    frames.cancel();
    image?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context)=>image==null
      ? const Center(child:Text('Waiting for screen…',style:TextStyle(color:Colors.white)))
      : Image(image:image!,gaplessPlayback:true,fit:BoxFit.contain,filterQuality:FilterQuality.low,
          errorBuilder:(_,_,_)=>const Center(child:Text('Waiting for next frame…')));
}
