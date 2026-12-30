import 'dart:async';

import 'package:flutter/material.dart';

import '../soul_night/living_motion.dart';
import '../soul_night/living_surfaces.dart';

import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/tokens.dart';
import '../routing/nav.dart';
import '../services/framework_client.dart';
import 'avatar.dart';
import 'glass_surface.dart';
import '../soul_night/appearance.dart';
import '../soul_night/souls.dart';
import '../soul_night/prism_widgets.dart';
import '../soul_night/prism_social_activity.dart';

class AvatarChoices extends StatelessWidget {
  const AvatarChoices({
    super.key,
    required this.name,
    required this.seed,
    required this.select,
  });
  final String name, seed;
  final ValueChanged<String> select;
  @override
  Widget build(BuildContext context) => context.soulNight
      ? Column(
          children: [
            const Text('Choose your soul'),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final soul in Soul.avatars)
                    Semantics(
                      selected: seed == 'orbit${soul.index}',
                      button: true,
                      child: InkWell(
                        onTap: () => select('orbit${soul.index}'),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 6, 6, 16),
                          child: Column(
                            children: [
                              SoulAvatar(
                                soul,
                                size: seed == 'orbit${soul.index}' ? 70 : 48,
                              ),
                              Text(
                                soul.name,
                                style: TextStyle(
                                  color: seed == 'orbit${soul.index}'
                                      ? context.palette.signalInfo
                                      : context.palette.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        )
      : Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            for (final (index, choice) in [
              'orbit0',
              'orbit1',
              'orbit2',
              'orbit3',
              'orbit4',
              'orbit5',
            ].indexed)
              LivingEntry(
                index: index,
                travel: 7,
                child: LivingControl(
                  selected: seed == choice,
                  child: Semantics(
                    selected: seed == choice,
                    child: IconButton(
                      tooltip: 'Avatar ${choice.substring(5)}',
                      onPressed: () => select(choice),
                      icon: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: seed == choice
                                ? context.palette.borderFocus
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: context.appearance?.living == true
                            ? PrismAvatar(
                                seed: choice,
                                name: name.isEmpty ? 'You' : name,
                                size: 30,
                              )
                            : WtAvatar(
                                seed: choice,
                                name: name.isEmpty ? 'You' : name,
                                size: 30,
                                showRing: false,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
}

Future<void> editGuest(BuildContext context) async {
  final state = AppScope.of(context);
  var name = state.user!.name;
  var seed = state.user!.avatarSeed;
  final save = await showDialog<bool>(
    context: context,
    animationStyle: context.appearance?.living == true && context.prismStill
        ? AnimationStyle.noAnimation
        : null,
    builder: (context) => LivingOverlay(
      child: StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Edit profile'),
          content: SingleChildScrollView(
            child: LivingCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LivingControl(
                    search: true,
                    child: TextFormField(
                      contextMenuBuilder: livingTextMenu,
                      initialValue: name,
                      maxLength: 32,
                      onChanged: (value) => update(() => name = value),
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                      ),
                    ),
                  ),
                  AvatarChoices(
                    name: name,
                    seed: seed,
                    select: (value) => update(() => seed = value),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            LivingControl(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ),
            LivingControl(
              enabled: name.trim().isNotEmpty,
              child: FilledButton(
                onPressed: name.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (save == true) {
    try {
      await state.editProfile(name, seed);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not save profile')));
      }
    }
  }
}

Future<void> showFriends(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  sheetAnimationStyle: context.appearance?.living == true
      ? context.sheetMotion
      : null,
  backgroundColor: Colors.transparent,
  builder: (context) => const LivingOverlay(child: _Friends()),
);

class _Friends extends StatefulWidget {
  const _Friends();
  @override
  State<_Friends> createState() => _FriendsState();
}

class _FriendsState extends State<_Friends> {
  final code = TextEditingController();
  List<Map<String, dynamic>> contacts = [], recent = [];
  List<FriendRequest> requests = [];
  Map<String, dynamic> feed = {};
  bool busy = false;
  String? notice;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
    timer = Timer.periodic(const Duration(seconds: 15), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    code.dispose();
    super.dispose();
  }

  Future<void> load([
    Future<dynamic> Function(FrameworkClient)? action,
    String? success,
  ]) async {
    if (busy || !mounted) return;
    final state = AppScope.of(context);
    final api = state.api;
    setState(() => busy = true);
    try {
      if (state.identity == null) await state.refreshNotifications();
      if (state.identity == null) throw StateError('No session');
      if (action != null) await action(api);
      if (!mounted) return;
      await Future.wait([
        api.contacts().then((items) => contacts = items),
        api.contacts(recent: true).then((items) => recent = items),
        api.friendRequests().then((items) => requests = items),
        api.notifications().then((data) => feed = data),
      ]);
      notice = success;
      if (action != null) unawaited(state.refreshNotifications());
    } catch (_) {
      notice = 'Could not update friends. Check code or connection.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final user = state.identity;
    final room = state.activeRoom;
    final profiles = feed['profiles'] as Map? ?? {};
    var ordinal = 0;
    Widget tile(Object identity, Map person, String label, Widget? trailing) =>
        LivingEntry(
          key: ValueKey(identity),
          index: ordinal++,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: context.appearance?.living == true
                ? PrismAvatar(
                    seed: person['avatar'] ?? 'orbit',
                    name: person['display_name'] ?? 'Guest',
                    status: label,
                  )
                : WtAvatar(
                    seed: person['avatar'] ?? 'orbit',
                    name: person['display_name'] ?? 'Guest',
                  ),
            title: Text(
              person['display_name'] ?? 'Guest',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              label,
              style: TextStyle(
                color: label == 'Online'
                    ? context.palette.signalSync
                    : context.palette.textSecondary,
              ),
            ),
            trailing: trailing,
          ),
        );
    Widget resolve(FriendRequest request, String status, IconData icon) =>
        LivingControl(
          enabled: !busy,
          child: IconButton(
            tooltip: status,
            onPressed: busy
                ? null
                : () => load((api) => api.resolveFriend(request.id, status)),
            icon: Icon(icon),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .88,
        child: _FriendsSurface(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Friends',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  LivingControl(
                    child: IconButton(
                      tooltip: context.appearance?.living == true
                          ? 'Close'
                          : null,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ],
              ),
              if (context.soulNight && contacts.isNotEmpty)
                SizedBox(
                  height: 92,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final person in contacts)
                        SizedBox(
                          width: 78,
                          child: Column(
                            children: [
                              WtAvatar(
                                seed: person['avatar'] ?? 'orbit',
                                name: person['display_name'] ?? 'Guest',
                                size: 52,
                                showRing: false,
                              ),
                              Text(
                                person['display_name'] ?? 'Guest',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: person['online'] == true
                                      ? context.palette.signalSync
                                      : context.palette.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              if (user != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: LivingControl(
                    search: true,
                    child: SelectableText(
                      user.friendCode,
                      contextMenuBuilder: livingTextMenu,
                    ),
                  ),
                  subtitle: const Text('Your friend code'),
                  trailing: LivingControl(
                    child: IconButton(
                      tooltip: 'Copy friend code',
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: user.friendCode));
                        setState(() => notice = 'Code copied');
                      },
                    ),
                  ),
                ),
              LivingControl(
                search: true,
                child: TextField(
                  controller: code,
                  contextMenuBuilder: livingTextMenu,
                  decoration: InputDecoration(
                    labelText: 'Friend code',
                    suffixIcon: LivingControl(
                      enabled: !busy,
                      child: IconButton(
                        tooltip: 'Send request',
                        icon: const Icon(Icons.person_add_alt_1),
                        onPressed: busy
                            ? null
                            : () => load((api) async {
                                await api.requestFriend(
                                  code.text.trim().toUpperCase(),
                                );
                                code.clear();
                              }, 'Request sent'),
                      ),
                    ),
                  ),
                ),
              ),
              if (busy) const LinearProgressIndicator(),
              if (notice != null)
                LivingEntry(key: ValueKey(notice), child: Text(notice!)),
              for (final invite in feed['room_invites'] ?? [])
                tile(
                  ('invite', invite['id']),
                  profiles[invite['from']] ?? {},
                  'Invited you to ${invite['room_name']}',
                  LivingControl(
                    enabled: !busy && room == null,
                    child: TextButton(
                      onPressed: busy || room != null
                          ? null
                          : () => load((api) async {
                              final joined = await state.admitted(
                                await api.acceptInvite(invite['id']),
                              );
                              if (!context.mounted) return;
                              final navigator = Navigator.of(context);
                              navigator.pop();
                              if (navigator.mounted) {
                                openRoom(navigator.context, joined);
                              }
                              unawaited(state.refreshNotifications());
                            }),
                      child: const Text('Join'),
                    ),
                  ),
                ),
              for (final request in requests.where(
                (request) => request.status == 'pending',
              ))
                if (request.to == user?.id)
                  tile(
                    ('request', request.id),
                    profiles[request.from] ?? {},
                    'Friend request',
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        resolve(request, 'accepted', Icons.check),
                        resolve(request, 'rejected', Icons.close),
                      ],
                    ),
                  )
                else
                  tile(
                    ('request', request.id),
                    profiles[request.to] ?? {},
                    'Request sent',
                    resolve(request, 'cancelled', Icons.cancel_outlined),
                  ),
              const Divider(),
              Text('Friends · ${contacts.length}'),
              for (final person in contacts)
                tile(
                  ('contact', person['id']),
                  person,
                  person['online'] ? 'Online' : 'Offline',
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (state.isHost && room != null)
                        LivingControl(
                          enabled: !busy,
                          child: IconButton(
                            tooltip: 'Invite to room',
                            onPressed: busy
                                ? null
                                : () => load(
                                    (api) =>
                                        api.inviteFriend(room.id, person['id']),
                                    'Room invite sent',
                                  ),
                            icon: const Icon(Icons.send_rounded),
                          ),
                        ),
                      for (final request in requests.where(
                        (request) =>
                            request.status == 'accepted' &&
                            [request.from, request.to].contains(person['id']),
                      ))
                        resolve(
                          request,
                          'removed',
                          Icons.person_remove_outlined,
                        ),
                    ],
                  ),
                ),
              if (recent.isNotEmpty) const Text('Recently watched with'),
              for (final person in recent)
                tile(
                  ('recent', person['id']),
                  person,
                  person['online'] ? 'Online' : 'Offline',
                  null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FriendsSurface extends StatelessWidget {
  const _FriendsSurface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => context.appearance?.living == true
      ? PrismSocialActivity(
          child: PrismPane(
            cut: true,
            backed: true,
            padding: EdgeInsets.zero,
            child: child,
          ),
        )
      : GlassSurface(
          tier: GlassTier.thick,
          radius: BorderRadius.circular(Radii.xl),
          child: child,
        );
}
