import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

/// Builds a preview controller for a picked video on native platforms, where
/// [XFile.path] is a filesystem path.
VideoPlayerController buildVideoPreviewController(XFile file) {
  return VideoPlayerController.file(File(file.path));
}