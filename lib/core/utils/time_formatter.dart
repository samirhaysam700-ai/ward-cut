String formatDurationMs(int milliseconds) {
  final clamped = milliseconds < 0 ? 0 : milliseconds;
  final totalSeconds = clamped ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

String formatPreciseTimecodeMs(int milliseconds) {
  final clamped = milliseconds < 0 ? 0 : milliseconds;
  final totalSeconds = clamped ~/ 1000;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final tenths = (clamped % 1000) ~/ 100;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}.$tenths';
}

String formatLastEditedAr(DateTime dateTime) {
  final now = DateTime.now();
  final diff = now.difference(dateTime);
  if (diff.inSeconds < 60) {
    return 'الآن';
  }
  if (diff.inMinutes < 60) {
    return 'منذ ${diff.inMinutes} د';
  }
  if (diff.inHours < 24) {
    return 'منذ ${diff.inHours} س';
  }
  if (diff.inDays < 7) {
    return 'منذ ${diff.inDays} يوم';
  }
  return '${dateTime.year}/${dateTime.month.toString().padLeft(2, '0')}/${dateTime.day.toString().padLeft(2, '0')}';
}
