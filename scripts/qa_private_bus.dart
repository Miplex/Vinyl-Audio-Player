// Standalone fallback for single-user CI where AF_UNIX is unavailable.
// Never used by the player. Prefer dbus-run-session on actual desktops.
// Do not run this fixture on shared machines: the bundled DBusServer does
// not authenticate local peers. Bind only on ephemeral IPv4 loopback.
import 'dart:io';

import 'package:dbus/dbus.dart';

Future<void> main(List<String> args) async {
  final bus = DBusServer();
  final address = await bus.listenAddress(DBusAddress.tcp('127.0.0.1'));
  try {
    final runner = await Process.start(
      args.single,
      [],
      mode: ProcessStartMode.inheritStdio,
      environment: {'DBUS_SESSION_BUS_ADDRESS': address.value},
    );
    exitCode = await runner.exitCode;
  } finally {
    await bus.close();
  }
}
