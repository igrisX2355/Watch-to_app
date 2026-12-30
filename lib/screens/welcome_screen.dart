import 'package:flutter/material.dart';
import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/app_state.dart';
import '../theme/text_styles.dart';
import '../theme/tokens.dart';
import '../widgets/ambient_background.dart';
import '../widgets/buttons.dart';

import '../widgets/wordmark.dart';
import '../widgets/social_sheet.dart';
import '../soul_night/appearance.dart';
import '../soul_night/themes.dart';
import '../soul_night/souls.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _name = TextEditingController();
  String _avatar='orbit0';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name to continue.');
      return;
    }
    setState(() => _saving = true);
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setString('displayName', name)) {
        throw StateError('Save failed');
      }
      await preferences.setString('avatarSeed',_avatar);
      if (mounted) AppScope.of(context).setDisplayName(name,avatar:_avatar);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save your name. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = context.type;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final tight =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        550;
    final brand = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if(context.soulNight) Momo(size:tight?80:148,mood:Mood.wave) else OrbitMark(
          size: wide
              ? 112
              : tight
              ? 54
              : 96,
        ),
        const SizedBox(height: 12),
        Wordmark(showMark: false, size: wide ? 48 : 36),
        if(context.soulNight) Text('Same sky. Same scene.',style:type.body),
        LivingControl(child: TextButton.icon(onPressed:()=>showThemes(context),icon:const Icon(Icons.auto_awesome_rounded),label:const Text('Themes'))),
      ],
    );
    final form = LivingCard(panel:true,child:Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What should we call you?',
          style: type.h2,
          textAlign: wide ? TextAlign.left : TextAlign.center,
        ),
        const SizedBox(height: 10),
        Text(
          'Friends see this name in rooms. Saved on this device.',
          textAlign: wide ? TextAlign.left : TextAlign.center,
          style: type.body.copyWith(color: palette.textSecondary),
        ),
        AvatarChoices(name:_name.text,seed:_avatar,select:(value)=>setState(()=>_avatar=value)),
        LivingControl(search:true,child: TextField(
          contextMenuBuilder:livingTextMenu,
          controller: _name,
          onChanged:(_)=>setState((){}),
          autofocus: !context.soulNight,
          maxLength: 32,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Display name',
            errorText: _error,
            errorMaxLines: 3,
            prefixIcon: const Icon(Icons.person_outline_rounded),
            filled: true,
            fillColor: palette.glassRegular,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
              borderSide: BorderSide(color: palette.borderStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Radii.lg),
              borderSide: BorderSide(color: palette.borderFocus, width: WtSize.focus),
            ),
          ),
        )),
        const SizedBox(height: 14),
        LivingControl(enabled:!_saving,child: WtButton(
          label: 'Start watching',
          trailing: Icons.arrow_forward_rounded,
          size: WtButtonSize.lg,
          expand: true,
          loading: _saving,
          onPressed: _submit,
        )),
      ],
    ));
    return Scaffold(
      body: AmbientBackground(living:true,
        intensity: 2,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 920 : 420),
                child: wide
                    ? Row(
                        children: [
                          Expanded(child: brand),
                          const SizedBox(width: 48),
                          Expanded(child: form),
                        ],
                      )
                    : Column(
                        children: [
                          brand,
                          SizedBox(height: tight ? 24 : 48),
                          form,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
