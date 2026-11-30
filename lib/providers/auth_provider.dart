import 'package:absence_management/models/domain.dart';
import 'package:absence_management/models/enums.dart';
import 'package:absence_management/services/attendance_repository.dart';
import 'package:absence_management/services/demo_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({required this.repository});

  final AttendanceRepository repository;

  Profile? _user;
  bool _busy = false;
  String? _error;

  Profile? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get busy => _busy;
  String? get error => _error;

  /// The mode follows the repository the app was built with (see main.dart),
  /// so widget tests that inject the demo repository stay in demo mode.
  bool get isDemo => repository is DemoAttendanceRepository;
  String get modeLabel => isDemo ? 'Démonstration' : 'Supabase';

  Future<bool> restoreSession() async {
    if (isDemo) return false;
    final current = Supabase.instance.client.auth.currentUser;
    if (current == null) return false;
    _busy = true;
    notifyListeners();
    try {
      _user = await _profileFor(
        current.id,
        current.email ?? '',
        current.appMetadata['role'],
      );
      return true;
    } catch (e) {
      _error = e.toString();
      if (e is RepositoryException) {
        await Supabase.instance.client.auth.signOut();
      }
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> signIn(
    String email,
    String password, {
    AppRole? demoRole,
  }) async {
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      if (email.trim().isEmpty || password.trim().isEmpty) {
        throw const RepositoryException(
          'Renseignez l’e-mail et le mot de passe.',
        );
      }
      if (isDemo) {
        if (password.length < 6) {
          throw const RepositoryException(
            'Mot de passe démo : 6 caractères minimum.',
          );
        }
        final role = demoRole ?? _roleFromEmail(email);
        final profiles = await repository.getProfiles();
        final matches = profiles.where((p) => p.role == role).toList();
        if (matches.isEmpty) {
          throw const RepositoryException('Profil introuvable.');
        }
        _user = matches.first;
      } else {
        final response = await Supabase.instance.client.auth.signInWithPassword(
          email: email.trim(),
          password: password,
        );
        final authUser = response.user;
        if (authUser == null) {
          throw const RepositoryException('Connexion refusée.');
        }
        try {
          _user = await _profileFor(
            authUser.id,
            authUser.email ?? '',
            authUser.appMetadata['role'],
          );
        } on RepositoryException {
          // Do not keep a Supabase session for an account the app cannot use.
          await Supabase.instance.client.auth.signOut();
          rethrow;
        }
      }
      return true;
    } on RepositoryException catch (e) {
      _error = e.message;
      return false;
    } on AuthException catch (e) {
      _error = e.message;
      return false;
    } catch (e) {
      _error = 'Connexion impossible : $e';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<Profile> _profileFor(
    String id,
    String email,
    Object? roleClaim,
  ) async {
    final profiles = await repository.getProfiles();
    return resolveProfile(
      id: id,
      email: email,
      roleClaim: roleClaim,
      profiles: profiles,
    );
  }

  /// The role always comes from the JWT `app_metadata`, because the RLS
  /// policies use it (`public.current_app_role()`). `profiles.role` is only
  /// display data, so the UI can never show screens the database will refuse.
  @visibleForTesting
  static Profile resolveProfile({
    required String id,
    required String email,
    required Object? roleClaim,
    required List<Profile> profiles,
  }) {
    final role = AppRole.values.where((r) => r.name == roleClaim).firstOrNull;
    if (role == null) {
      throw const RepositoryException(
        'Aucun rôle attribué à ce compte. Contactez l’administration.',
      );
    }
    final profile = profiles.where((p) => p.id == id).firstOrNull;
    return Profile(
      id: id,
      fullName: profile?.fullName ?? email.split('@').first,
      role: role,
      classId: profile?.classId,
    );
  }

  AppRole _roleFromEmail(String email) {
    final value = email.toLowerCase();
    if (value.contains('teacher') || value.contains('prof')) {
      return AppRole.teacher;
    }
    if (value.contains('director') || value.contains('admin')) {
      return AppRole.director;
    }
    return AppRole.student;
  }

  Future<void> signOut() async {
    if (!isDemo) await Supabase.instance.client.auth.signOut();
    _user = null;
    _error = null;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
