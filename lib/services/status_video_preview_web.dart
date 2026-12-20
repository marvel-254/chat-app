import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

/// Builds a preview controller for a picked video on web, where image_picker
/// returns a blob URL as [XFile.path]. `VideoPlayerController.file` is
/// unsupported on web, so the blob URL is fed to `networkUrl`.
VideoPlayerController buildVideoPreviewController(XFile file) {
  assert(kIsWeb, 'web build must call the web implementation');
  return VideoPlayerController.networkUrl(Uri.parse(file.path));
}