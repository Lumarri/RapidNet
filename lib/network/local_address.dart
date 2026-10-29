import 'dart:io';

class LocalAddress {
  const LocalAddress(this.interfaceName, this.address);

  final String interfaceName;
  final String address;

  String url(int port) => 'http://$address:$port';

  int get priority {
    final name = interfaceName.toLowerCase();
    if (RegExp(r'^(ap|softap|swlan|rndis|usb|bnep)').hasMatch(name)) {
      return 0;
    }
    if (name.contains('wlan') || name.contains('wi-fi')) return 1;
    if (name.contains('eth') || name.contains('en')) return 2;
    return 3;
  }

  static bool isPrivateIpv4(String address) {
    if (!RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(address)) return false;
    final parts = address.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((p) => p == null || p < 0 || p > 255)) {
      return false;
    }
    return parts[0] == 10 ||
        (parts[0] == 172 && parts[1]! >= 16 && parts[1]! <= 31) ||
        (parts[0] == 192 && parts[1] == 168);
  }

  static Future<List<LocalAddress>> discover() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    final result = <LocalAddress>[];
    for (final network in interfaces) {
      // Cellular and VPN addresses may also be private, but are not the
      // phone's hotspot address. Never recommend them to the receiver.
      if (RegExp(r'^(rmnet|ccmni|pdp|v4-rmnet|tun|tap|clat)')
          .hasMatch(network.name.toLowerCase())) {
        continue;
      }
      for (final ip in network.addresses) {
        if (isPrivateIpv4(ip.address)) {
          result.add(LocalAddress(network.name, ip.address));
        }
      }
    }
    result.sort((a, b) {
      final byPriority = a.priority.compareTo(b.priority);
      return byPriority != 0 ? byPriority : a.address.compareTo(b.address);
    });
    return result;
  }
}
