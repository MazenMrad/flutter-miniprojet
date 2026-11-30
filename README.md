# Assiduité — gestion centralisée des absences

Application Flutter pour étudiants, enseignants et direction. Elle couvre la consultation de l'assiduité, l'auto-déclaration, la validation, les réclamations avec escalade, l'emploi du temps, les statistiques et un journal d'audit.

## Démarrage (Supabase)

```bash
flutter pub get
flutter run -d chrome
```

L'URL du projet et la **publishable key** sont des valeurs par défaut dans `lib/config.dart`. Cette clé est publique par conception (elle est incluse dans chaque build web) ; les données sont protégées par RLS. Ne jamais y mettre la clé secrète ni la service role key.

Pour utiliser un autre projet Supabase :

```bash
flutter run -d chrome ^
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co ^
  --dart-define=SUPABASE_KEY=<publishable-key>
```

## Mode démonstration (sans backend)

```bash
flutter run -d chrome --dart-define=DEMO=true
```

Les données sont en mémoire. Choisissez un profil sur l'écran de connexion et utilisez `demo1234`. Les tests (`flutter test`) utilisent toujours le dépôt de démonstration. La dépendance est volontairement limitée à `supabase_flutter` v2 (`^2.9.0`) ; la v3 apporte des changements cassants.

## Base de données

1. Appliquer `supabase/migrations/202611240001_initial_schema.sql` , `202611240002_late_minutes.sql`, `202611300001_review_fixes.sql` puis `202611300002_integrity_rules.sql` dans le SQL Editor du projet.
2. (Optionnel, environnement de développement) appliquer `supabase/seed.sql`, puis `supabase/seed_more.sql` pour un jeu de données complet : 4 classes, 7 enseignants, 8 matières, 40 élèves, 4 semaines d'emploi du temps (~240 séances), ~1 300 présences et 25 réclamations à toutes les étapes. Deux élèves dépassent le seuil d'absences pour illustrer l'alerte du directeur. Avant une démonstration, exécuter `supabase/refresh_demo_dates.sql` : il décale ces données par semaines entières pour que la semaine en cours soit de nouveau « cette semaine » (jours et heures conservés, relançable sans risque).
3. Créer les comptes Auth et attribuer le rôle dans **`app_metadata`**, jamais `user_metadata` (modifiable par l'utilisateur) :

```sql
update auth.users
set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"role":"teacher"}'::jsonb
where email = 'teacher@demo.school';
```

Rôles acceptés : `student`, `teacher`, `director`. Créer aussi une ligne correspondante dans `public.profiles` et, pour les étudiants, dans `public.enrollments`.

### Sécurité

- RLS activée sur toutes les tables, avec des politiques par rôle et par propriétaire.
- Les privilèges de mise à jour sont limités aux colonnes métier (un enseignant ne peut pas réattribuer une déclaration à un autre étudiant).
- Les rôles sont lus depuis `app_metadata` via `public.current_app_role()` ; après une modification de rôle, l'utilisateur doit se reconnecter pour rafraîchir son JWT.
- Les triggers `audit_write()` enregistrent chaque insertion/mise à jour de déclaration, réclamation et règle dans `public.audit_log`. Le directeur voit le journal complet, les autres acteurs voient leurs propres actions.
- Les tables du schéma `public` ne sont plus exposées automatiquement à l'API Data : le migration accorde explicitement les droits à `authenticated`.

## Workflow

1. L'étudiant accède à sa séance depuis l'emploi du temps et déclare présent / absent / retard (avec minutes de retard).
2. L'enseignant valide, rejette ou corrige les déclarations de ses séances, y compris après validation.
3. L'étudiant conteste une absence validée dans le délai autorisé ; l'enseignant accepte, rejette ou escalade au directeur.
4. Le directeur statue en dernier ressort, consulte les statistiques, ajuste les règles et vérifie le journal d'audit.

Les règles du `public.institution_rules` sont appliquées à l'exécution : `claim_delay_days` limite la contestation, `late_threshold_minutes` convertit un long retard en absence effective, et `max_absences` déclenche un alerting étudiant/directeur.

## Vérification

```bash
flutter analyze
flutter test
```
