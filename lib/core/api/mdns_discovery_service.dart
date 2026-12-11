import 'dart:async';

import 'package:bonsoir/bonsoir.dart';

class DiscoveredOctoPrint {
  const DiscoveredOctoPrint({
    required this.name,
    required this.host,
    required this.port,
    required this.url,
    this.path,
  });

  final String name;
  final String host;
  final int port;
  final String url;
  final String? path;

  static String buildUrl({
    required String host,
    required int port,
    String? path,
  }) {
    final cleanHost = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
    final formattedHost =
        cleanHost.contains(':') && !cleanHost.startsWith('[')
            ? '[$cleanHost]'
            : cleanHost;
    final scheme = port == 443 ? 'https' : 'http';
    final portSuffix =
        (scheme == 'http' && port == 80) || (scheme == 'https' && port == 443)
            ? ''
            : ':$port';
    var normalizedPath = (path ?? '').trim();
    if (normalizedPath == '/') {
      normalizedPath = '';
    } else if (normalizedPath.isNotEmpty && !normalizedPath.startsWith('/')) {
      normalizedPath = '/$normalizedPath';
    }
    return '$scheme://$formattedHost$portSuffix$normalizedPath';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredOctoPrint &&
          name == other.name &&
          host == other.host &&
          port == other.port &&
          url == other.url &&
          path == other.path;

  @override
  int get hashCode => Object.hash(name, host, port, url, path);

  @override
  String toString() => 'DiscoveredOctoPrint(name: $name, url: $url)';
}

class MdnsDiscoveryService {
  MdnsDiscoveryService({
    this.serviceType = '_octoprint._tcp',
    this.discoveryFactory,
  });

  final String serviceType;
  final BonsoirDiscovery Function(String type)? discoveryFactory;

  BonsoirDiscovery? _activeDiscovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _eventSubscription;

  /// Discovers OctoPrint instances advertising [_octoprint._tcp] on the LAN
  /// and emits the live deduplicated list of [DiscoveredOctoPrint] servers.
  Stream<List<DiscoveredOctoPrint>> discover() {
    final controller = StreamController<List<DiscoveredOctoPrint>>.broadcast();
    final found = <String, DiscoveredOctoPrint>{};

    void emitSorted() {
      if (controller.isClosed) return;
      final list = found.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      controller.add(list);
    }

    controller.onListen = () async {
      await stop();
      final discovery = discoveryFactory != null
          ? discoveryFactory!(serviceType)
          : BonsoirDiscovery(type: serviceType, printLogs: false);
      _activeDiscovery = discovery;

      try {
        await discovery.initialize();
        _eventSubscription = discovery.eventStream?.listen(
          (event) {
            switch (event) {
              case BonsoirDiscoveryServiceFoundEvent(:final service):
                discovery.serviceResolver.resolveService(service);
              case BonsoirDiscoveryServiceResolvedEvent(:final service):
              case BonsoirDiscoveryServiceUpdatedEvent(:final service):
                final parsed = _toDiscovered(service);
                if (parsed != null) {
                  found[service.name] = parsed;
                  emitSorted();
                }
              case BonsoirDiscoveryServiceLostEvent(:final service):
                if (found.remove(service.name) != null) {
                  emitSorted();
                }
              case BonsoirDiscoveryStartedEvent():
              case BonsoirDiscoveryServiceResolveFailedEvent():
              case BonsoirDiscoveryStoppedEvent():
              case BonsoirDiscoveryUnknownEvent():
                break;
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!controller.isClosed) {
              controller.addError(error, stackTrace);
            }
          },
        );
        await discovery.start();
      } catch (e, st) {
        if (!controller.isClosed) {
          controller.addError(e, st);
        }
      }
    };

    controller.onCancel = () async {
      await stop();
      if (!controller.isClosed) {
        await controller.close();
      }
    };

    return controller.stream;
  }

  DiscoveredOctoPrint? _toDiscovered(BonsoirService service) {
    final host = _pickBestHost(service);
    if (host == null || host.isEmpty) return null;
    final port = service.port > 0 ? service.port : 80;
    final path = service.attributes['path'];
    final url = DiscoveredOctoPrint.buildUrl(
      host: host,
      port: port,
      path: path,
    );
    return DiscoveredOctoPrint(
      name: service.name,
      host: host,
      port: port,
      url: url,
      path: path,
    );
  }

  String? _pickBestHost(BonsoirService service) {
    // Prefer IPv4 address if available, then hostname, then any hostAddress.
    for (final addr in service.hostAddresses) {
      if (addr.isNotEmpty && !addr.contains(':')) {
        return addr;
      }
    }
    if (service.hostname != null && service.hostname!.isNotEmpty) {
      return service.hostname;
    }
    return service.hostAddress;
  }

  Future<void> stop() async {
    final sub = _eventSubscription;
    _eventSubscription = null;
    if (sub != null) {
      await sub.cancel();
    }
    final discovery = _activeDiscovery;
    _activeDiscovery = null;
    if (discovery != null && !discovery.isStopped) {
      try {
        await discovery.stop();
      } catch (_) {
        // Ignore stop errors if discovery never started.
      }
    }
  }

  Future<void> dispose() => stop();
}
