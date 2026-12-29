import '../../domain/models/shield_models.dart';
import 'desktop_autowire_stub.dart'
    if (dart.library.io) 'desktop_autowire_io.dart' as impl;

abstract class DesktopAutoWireService {
  bool get isSupported;
  bool get isWindowsSystemProxySupported;
  String get osDisplayName;

  Future<List<AutoWireStatus>> applyOnToggle({
    required int port,
    required String localToken,
  });

  Future<List<AutoWireStatus>> restoreOnToggleOff();

  /// Removes any leftover loopback `127.0.0.1:*/proxy.pac` system proxy left behind
  /// by an unclean crash or forced shutdown when the shield is NOT running.
  Future<void> healStaleLoopbackProxyIfStopped();

  Future<bool> isLaunchAtLoginEnabled();

  Future<bool> setLaunchAtLogin(bool enable);

  Future<WindowsProxyState> inspectWindowsProxy({
    String? pacUrl,
    String? caCertPath,
  });

  Future<WindowsProxyState> installLocalCaCert(
    String caCertPath, {
    String? pacUrl,
  });

  Future<WindowsProxyState> setWindowsSystemProxy({
    required bool enable,
    required String pacUrl,
    String? caCertPath,
  });
}

DesktopAutoWireService createDesktopAutoWireService() =>
    impl.createPlatformDesktopAutoWireService();
