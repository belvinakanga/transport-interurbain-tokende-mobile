import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// Paiement direct à l'agence par MTN MoMo (option 3).
///
/// Le serveur décide : tant que `GET /paiements-agence/configuration`
/// répond `actif: false`, l'application garde exactement son parcours
/// actuel. Activer l'option côté backend suffit, sans nouvelle version.
///
/// Parcours actif :
///   POST /paiements-agence          corps du tunnel + telephone → reference
///   GET  /paiements-agence/{ref}    toutes les 5 s jusqu'à un statut final
class PaiementAgenceService {
  const PaiementAgenceService._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static bool? _actif;

  /// Dernière valeur connue, sans appel réseau (faux tant qu'inconnue).
  static bool get actifConnu => _actif ?? false;

  /// L'option est-elle active côté serveur ? Faux si l'API ne répond pas :
  /// on retombe alors sur le parcours habituel.
  static Future<bool> actif({bool forcer = false}) async {
    if (_actif != null && !forcer) return _actif!;

    try {
      final reponse = await http
          .get(
            Uri.parse('${AppConfig.baseUrl}/paiements-agence/configuration'),
            headers: {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));

      if (reponse.statusCode == 200) {
        final corps = jsonDecode(reponse.body);
        _actif = corps is Map && corps['actif'] == true;
        return _actif!;
      }
    } catch (_) {
      // Réseau indisponible : parcours habituel.
    }

    return false;
  }

  /// Envoie la demande de paiement. Renvoie la transaction (`reference`,
  /// `statut`…) ou lève [PaiementAgenceException] avec le message serveur.
  static Future<Map<String, dynamic>> initier(
    Map<String, dynamic> corps,
    String telephone,
  ) async {
    final reponse = await http
        .post(
          Uri.parse('${AppConfig.baseUrl}/paiements-agence'),
          headers: await _entetes(),
          body: jsonEncode({...corps, 'telephone': telephone}),
        )
        .timeout(const Duration(seconds: 45));

    final donnees = _decoder(reponse.body);

    if (reponse.statusCode == 202 && donnees['transaction'] is Map) {
      return Map<String, dynamic>.from(donnees['transaction'] as Map);
    }

    throw PaiementAgenceException(_message(donnees, reponse.statusCode));
  }

  /// Interroge le serveur jusqu'à un statut final (3 minutes au plus).
  /// [annule] permet d’arrêter le suivi si l’écran est fermé.
  static Future<Map<String, dynamic>> suivre(
    String reference, {
    bool Function()? annule,
  }) async {
    Map<String, dynamic> derniere = {
      'reference': reference,
      'statut': 'en_attente',
    };

    for (var i = 0; i < 36; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      if (annule?.call() ?? false) break;

      try {
        final reponse = await http
            .get(
              Uri.parse('${AppConfig.baseUrl}/paiements-agence/$reference'),
              headers: await _entetes(),
            )
            .timeout(const Duration(seconds: 30));

        final donnees = _decoder(reponse.body);
        if (reponse.statusCode == 200 && donnees['transaction'] is Map) {
          derniere = Map<String, dynamic>.from(donnees['transaction'] as Map);
          if (estFinal(derniere['statut']?.toString())) return derniere;
        }
      } catch (_) {
        // Coupure passagère : on réessaie au tour suivant.
      }
    }

    return derniere;
  }

  static bool estFinal(String? statut) => const [
    'finalisee',
    'echouee',
    'a_rembourser',
    'remboursee',
    'erreur',
  ].contains(statut);

  static Future<Map<String, String>> _entetes() async {
    final jeton = await _storage.read(key: 'auth_token');
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (jeton != null && jeton.isNotEmpty) 'Authorization': 'Bearer $jeton',
    };
  }

  static Map<String, dynamic> _decoder(String corps) {
    try {
      final d = jsonDecode(corps);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    return {};
  }

  static String _message(Map<String, dynamic> d, int statut) {
    if (d['errors'] is Map) {
      final premiers = (d['errors'] as Map).values
          .expand((v) => v is List ? v : [v])
          .map((v) => v.toString());
      if (premiers.isNotEmpty) return premiers.first;
    }
    final m = d['message']?.toString().trim();
    if (m != null && m.isNotEmpty) return m;
    return statut == 401
        ? 'Votre session a expiré. Veuillez vous reconnecter.'
        : 'Le paiement n’a pas pu être lancé. Réessayez.';
  }
}

class PaiementAgenceException implements Exception {
  final String message;
  const PaiementAgenceException(this.message);

  @override
  String toString() => message;
}
