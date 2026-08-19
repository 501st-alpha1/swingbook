import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

Future<bool> requestAudioPermission() async {
  // Check Android version
  if (Platform.isAndroid) {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;
    
    // Android 13+ (API 33+) uses granular media permissions
    if (sdkInt >= 33) {
      final status = await Permission.audio.request();
      return status.isGranted;
    } else {
      // Android 12 and below use legacy storage permission
      final status = await Permission.storage.request();
      return status.isGranted;
    }
  }
  
  // iOS or other platforms
  return true;
}

Future<bool> hasAudioPermission() async {
  if (Platform.isAndroid) {
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;
    
    if (sdkInt >= 33) {
      return await Permission.audio.isGranted;
    } else {
      return await Permission.storage.isGranted;
    }
  }
  return true;
}
