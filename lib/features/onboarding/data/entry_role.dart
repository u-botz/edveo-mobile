/// A pre-login experience preference. Account access still comes from the server.
enum EntryRole {
  educator,
  student;

  static EntryRole? fromQuery(String? value) => switch (value) {
    'educator' || 'teacher' => EntryRole.educator,
    'student' => EntryRole.student,
    _ => null,
  };

  String get signInTitle =>
      this == educator ? 'Educator sign in' : 'Student sign in';
}
