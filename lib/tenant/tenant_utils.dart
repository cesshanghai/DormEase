/// "room 5" -> "room 5", "5" -> "Room 5" (never "Room room 5").
String roomLabel(String? number) {
  final n = (number ?? '').trim();
  if (n.isEmpty) return 'No room yet';
  return n.toLowerCase().startsWith('room') ? n : 'Room $n';
}
