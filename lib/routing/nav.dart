import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../screens/room_screen.dart';
import 'routes.dart';

void openRoom(BuildContext context, Room room) {
  final state = AppScope.of(context);
  state.openRoom(room);
  Navigator.of(context).push(fadeRoute(const RoomScreen(), stationaryPlayer: true)).then((_) {
    state.leaveRoom();
  });
}
