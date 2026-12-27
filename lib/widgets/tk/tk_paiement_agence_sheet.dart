import 'package:flutter/material.dart';

import '../../services/paiement_agence_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_text.dart';
import 'tk_button.dart';
import 'tk_field.dart';

/// Paiement MTN MoMo directement à l'agence (option 3).
///
/// Feuille autonome : saisie du numéro, envoi de la demande, attente de la
/// validation sur le téléphone, puis résultat. Renvoie la transaction
/// finale (`statut == 'finalisee'` en cas de succès, avec `achat`), ou
/// `null` si le passager ferme sans payer.
///
/// Utilisée par l'écran Paiement et par « Payer » dans Mes voyages, et
/// seulement quand [PaiementAgenceService.actif] est vrai.
class TkPaiementAgenceSheet extends StatefulWidget {
  final Map<String, dynamic> corps;
  final String montant;
  final String? telephone;

  const TkPaiementAgenceSheet({
    super.key,
    required this.corps,
    required this.montant,
    this.telephone,
  });

  static Future<Map<String, dynamic>?> ouvrir(
    BuildContext context, {
    required Map<String, dynamic> corps,
    required String montant,
    String? telephone,
  }) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => TkPaiementAgenceSheet(
        corps: corps,
        montant: montant,
        telephone: telephone,
      ),
    );
  }

  @override
  State<TkPaiementAgenceSheet> createState() => _TkPaiementAgenceSheetState();
}

enum _Etape { saisie, envoi, attente, succes, echec }

class _TkPaiementAgenceSheetState extends State<TkPaiementAgenceSheet> {
  late final TextEditingController _telephone = TextEditingController(
    text: widget.telephone?.trim().isNotEmpty == true
        ? widget.telephone!.trim()
        : '242',
  );

  _Etape _etape = _Etape.saisie;
  String? _erreurSaisie;
  String? _message;
  Map<String, dynamic>? _transaction;
  bool _ferme = false;

  @override
  void dispose() {
    _ferme = true;
    _telephone.dispose();
    super.dispose();
  }

  Future<void> _payer() async {
    final numero = _telephone.text.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^242\d{9}$').hasMatch(numero)) {
      setState(() => _erreurSaisie = 'Format attendu : 242XXXXXXXXX');
      return;
    }

    setState(() {
      _erreurSaisie = null;
      _etape = _Etape.envoi;
    });

    try {
      final t = await PaiementAgenceService.initier(widget.corps, numero);
      if (!mounted) return;
      setState(() {
        _transaction = t;
        _etape = _Etape.attente;
      });

      final fin = await PaiementAgenceService.suivre(
        t['reference'].toString(),
        annule: () => _ferme,
      );
      if (!mounted) return;
      _terminer(fin);
    } on PaiementAgenceException catch (e) {
      if (!mounted) return;
      setState(() {
        _etape = _Etape.echec;
        _message = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _etape = _Etape.echec;
        _message = 'Impossible de contacter le serveur.';
      });
    }
  }

  void _terminer(Map<String, dynamic> t) {
    final statut = t['statut']?.toString();
    setState(() {
      _transaction = t;
      if (statut == 'finalisee') {
        _etape = _Etape.succes;
      } else if (PaiementAgenceService.estFinal(statut)) {
        _etape = _Etape.echec;
        _message = statut == 'a_rembourser'
            ? 'Votre paiement a été reçu, mais le billet n’a pas pu être émis '
                  '(${t['message'] ?? 'siège indisponible'}). '
                  'L’agence va vous rembourser.'
            : (t['message']?.toString() ?? 'Le paiement n’a pas abouti.');
      } else {
        // Toujours en attente après 3 minutes.
        _etape = _Etape.echec;
        _message =
            'Paiement toujours en cours de validation. '
            'Vérifiez « Mes voyages » dans quelques minutes.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sombre = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: sombre ? AppColors.fondSombre : Colors.white,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.xl),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _contenu(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _contenu(BuildContext context) {
    switch (_etape) {
      case _Etape.saisie:
      case _Etape.envoi:
        return [
          Text(
            'Payer avec MTN Mobile Money',
            style: AppText.sousTitre(context),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Montant : ${widget.montant}. Le paiement est versé directement à l’agence.',
            style: AppText.corps(context),
          ),
          const SizedBox(height: AppSpacing.lg),
          TkField(
            label: 'Numéro MTN Mobile Money',
            placeholder: '242XXXXXXXXX',
            controller: _telephone,
            clavier: TextInputType.phone,
            iconeGauche: Icons.phone_outlined,
            messageErreur: _erreurSaisie,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Vous recevrez une demande de confirmation sur ce numéro.',
            style: AppText.petit(context).copyWith(fontSize: 12),
          ),
          const SizedBox(height: AppSpacing.lg),
          TkButton(
            libelle: 'Payer ${widget.montant}',
            enChargement: _etape == _Etape.envoi,
            onPressed: _etape == _Etape.envoi ? null : _payer,
          ),
          const SizedBox(height: AppSpacing.xs),
          TkButton(
            libelle: 'Annuler',
            variante: TkButtonVariante.contour,
            onPressed: _etape == _Etape.envoi
                ? null
                : () => Navigator.pop(context),
          ),
        ];

      case _Etape.attente:
        return [
          const SizedBox(height: AppSpacing.md),
          const Center(
            child: CircularProgressIndicator(color: AppColors.orange),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Validez sur votre téléphone',
            textAlign: TextAlign.center,
            style: AppText.sousTitre(context),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Une demande MTN de ${widget.montant} a été envoyée au '
            '${_transaction?['telephone'] ?? _telephone.text}. '
            'Saisissez votre code secret pour confirmer.',
            textAlign: TextAlign.center,
            style: AppText.corps(context),
          ),
          const SizedBox(height: AppSpacing.lg),
        ];

      case _Etape.succes:
        final achat = _transaction?['achat'];
        return [
          const Icon(Icons.check_circle, color: AppColors.vert, size: 56),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Paiement confirmé',
            textAlign: TextAlign.center,
            style: AppText.sousTitre(context),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            achat is Map && achat['reference'] != null
                ? 'Référence ${achat['reference']}. Vos billets sont dans « Mes voyages ».'
                : 'Vos billets sont dans « Mes voyages ».',
            textAlign: TextAlign.center,
            style: AppText.corps(context),
          ),
          const SizedBox(height: AppSpacing.lg),
          TkButton(
            libelle: 'Continuer',
            onPressed: () => Navigator.pop(context, _transaction),
          ),
        ];

      case _Etape.echec:
        return [
          const Icon(Icons.error_outline, color: AppColors.rouge, size: 56),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Paiement non abouti',
            textAlign: TextAlign.center,
            style: AppText.sousTitre(context),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            _message ?? '',
            textAlign: TextAlign.center,
            style: AppText.corps(context),
          ),
          const SizedBox(height: AppSpacing.lg),
          // Pas de nouvel essai si l'argent est peut-être déjà parti.
          if (_transaction == null ||
              const ['echouee', 'erreur'].contains(_transaction?['statut']))
            TkButton(
              libelle: 'Réessayer',
              onPressed: () => setState(() {
                _etape = _Etape.saisie;
                _transaction = null;
              }),
            ),
          const SizedBox(height: AppSpacing.xs),
          TkButton(
            libelle: 'Fermer',
            variante: TkButtonVariante.contour,
            onPressed: () => Navigator.pop(context, _transaction),
          ),
        ];
    }
  }
}
