# Réserver un voyage

## Le parcours

```
Accueil
   │  départ, arrivée, date
   ▼
Résultats de recherche
   │  choix d'un trajet
   ▼
Détails du trajet
   │
   ▼
Sélection des sièges
   │  un siège par voyageur
   ▼
Informations voyageurs
   │  nom, téléphone, pièce
   ▼
Récapitulatif
   │  vérification du total
   ▼
Paiement
   │  mobile money
   ▼
Billet avec QR code
```

## 1. Recherche

`home/widgets/home_search_card.dart` : départ, arrivée, date.

Les villes viennent du **référentiel partagé** avec le back-office, via
`GET /api/villes` et `VillesService` (cache en mémoire, repli local si
l'API est injoignable). Avant, chaque côté avait sa propre liste et les
orthographes divergeaient.

## 2. Résultats

`search/search_results_screen.dart` consomme `GET /api/trajets`.

**Seuls les trajets d'agences actives sont renvoyés** : suspendre une
agence retire ses trajets de la vente sans rien supprimer.

Les horaires affichés viennent des champs déjà mis en forme par le serveur
(`heure_depart_libelle`, `duree_libelle`…), lus par
`lib/utils/format_trajet.dart`. Ce dernier garde un repli local, mais
**n'invente jamais de valeur** : quand la donnée manque, il renvoie `null`
et l'écran masque la ligne au lieu d'afficher un tiret.

## 3. Sélection des sièges

`booking/seat_selection_screen.dart`, alimenté par
`GET /api/trajets/{id}/sieges`.

Un siège peut être occupé par une réservation **ou** par un achat au
guichet — la table `sieges` porte les deux rattachements.

## 4. Informations voyageurs

`booking/passenger_information_screen.dart` : un formulaire par siège
retenu.

## 5. Récapitulatif

`booking/booking_summary_screen.dart` : trajet, voyageurs, sièges, total.

## 6. Paiement

`booking/payment_screen.dart` — 1599 lignes, le plus gros écran du
parcours.

### En ce moment : paiement débranché

`AppConfig.paiementEnLigneActif = false`. **Tous les modes de règlement,
mobile money compris, partent vers `POST /achats`**, que le backend valide
directement avec `statut => 'payé'` — sans paiement réel. C'est le mode
voulu pour les tests fonctionnels.

Dans cet état :

- le numéro de téléphone n'est plus exigé ;
- l'écran annonce « Mode test : l'achat est validé sans paiement réel » au
  lieu de promettre une demande de confirmation qui n'arrivera pas.

Côté backend, `OPENPAY_ACTIF=false` retire les routes OpenPay et son
webhook : elles répondent `404`.

**Les deux drapeaux doivent rester accordés.** Si le mobile croit OpenPay
actif alors que le backend ne déclare plus les routes, l'achat en mobile
money échoue sur un `404`.

### Quand le paiement en ligne est rebranché

```
Flutter                     Laravel                  OpenPay
   ├─ POST /api/openpay/initiate ──────────────────────▶│
   │◀──────────── référence ────────────────────────────│
   │                                                     │
   │        (le client valide sur son téléphone)         │
   │                                                     │
   │   ◀──── webhook ─── Laravel ◀───────────────────────│
   ├─ GET /api/openpay/status/{ref} ─▶ statut            │
```

L'application interroge l'état jusqu'à confirmation. Les trois issues sont
signalées par un toast du ton correspondant :

```dart
TkToast.succes(context,  'Paiement confirmé');
TkToast.attente(context, 'Paiement en cours de validation');
TkToast.erreur(context,  'Paiement refusé');
```

### Paiement direct à l'agence — option 3 (désactivé par défaut)

`PaiementAgenceService.actif()` lit `GET /paiements-agence/configuration`.
Si le serveur répond `actif: true` (drapeau `TOKENDE_PAIEMENT_AGENCES_ACTIF`
du backend), le Mobile Money de l'écran Paiement et « Payer » dans Mes
voyages passent par `TkPaiementAgenceSheet` au lieu de `/achats`,
`/reservations/{id}/payer` ou OpenPay. Sinon, rien ne change. Activer
l'option ne demande **aucune nouvelle version** de l'application.

- MTN seulement (« Airtel · bientôt » grisé) ;
- `POST /paiements-agence` (corps du tunnel ou `reservation_id` +
  `telephone`), l'argent va directement sur le compte MTN de l'agence ;
- suivi `GET /paiements-agence/{reference}` toutes les 5 s, 3 min au plus ;
- `finalisee` = succès ; `echouee`/`erreur` = « Réessayer » ;
  `a_rembourser` = payé sans billet, l'agence rembourse.

Code : `lib/services/paiement_agence_service.dart`,
`lib/widgets/tk/tk_paiement_agence_sheet.dart`. Détails serveur :
`docs/paiement-agences.md` du backend.

## Les frais de service

Le voyageur paie le prix de l'agence **plus 100 FCFA de frais de service
par billet**. Le récapitulatif et l'écran de paiement en montrent le
détail, au lieu d'un total sec :

```
Billets           2 × 15 000 FCFA      30 000 FCFA
Frais de service  2 × 100 FCFA            200 FCFA
──────────────────────────────────────────────────
Total à payer                          30 200 FCFA
```

Le tarif est lu sur l'API (`TarifService`, repli à 100 hors ligne), jamais
écrit en dur : il ne peut plus diverger du montant facturé.

> Avant, l'application affichait 30 000 et le serveur débitait 30 200.

Le partage de ces frais entre Tokende et l'agence est interne et n'apparaît
nulle part côté client. Détail complet dans `docs/frais-de-service.md` du
dépôt backend.

## 7. Billet

Voir [billets.md](billets.md).

## Statuts et vocabulaire

Les statuts arrivent avec des casses variables. `TkChip.statut()` normalise
avant de choisir la couleur.

| Statut | Traité comme | Puce |
|---|---|---|
| `payée` | honoré | vert |
| `Confirmée` | **honoré** | vert |
| `en attente` | en cours | ambre |
| `annulée`, `failed` | échec | rouge |

Un voyage honoré débloque « Voir mon billet » et « Donner mon avis ».
