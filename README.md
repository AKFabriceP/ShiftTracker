# ShiftTracker

Feuille de temps et pointage des quarts de travail (PWA Vue 3 + Supabase).

> Documentation complète à venir (phase 8).

## Prérequis

- Node.js 22.18+ ou 24.12+
- [Supabase CLI](https://supabase.com/docs/guides/cli)
- Docker Desktop **démarré** (requis par `supabase start`)

## Installation

```sh
npm install
supabase start          # premier lancement : téléchargement des images (plusieurs minutes)
supabase status         # affiche l'URL de l'API et la clé publishable
```

Copier `.env.example` en `.env.local` et y reporter la clé publishable affichée par `supabase status`.

## Développement

```sh
npm run dev             # application : http://localhost:5173
```

Studio Supabase local : <http://127.0.0.1:54323>

## Scripts utiles

| Commande            | Rôle                                                  |
| ------------------- | ----------------------------------------------------- |
| `npm run db:reset`  | Reconstruit la base locale (migrations + `seed.sql`)  |
| `npm run db:seed`   | Crée les 4 comptes de test (NIP 123456) et les données de démo, après `db:reset` |
| `npm run db:test`   | Lance les tests pgTAP (`supabase/tests`)              |
| `npm run db:types`  | Régénère `src/types/database.ts` (base locale)        |
| `npm run test:unit` | Tests unitaires (Vitest)                              |
| `npm run lint`      | Lint (oxlint + ESLint)                                |
| `npm run build`     | Vérification des types + build de production          |

## Sécurité

- Ne jamais committer `.env.local` ni la clé secrète Supabase.
- Ne jamais lancer `supabase db reset --linked` sur la production.
- Aucune donnée d'employé dans le dépôt : les sauvegardes (`backups/`) restent locales et chiffrées.
