# drift_query_doctor_flutter example

A small recipe app on an in-memory drift database. Some screens run slow queries on purpose:

- **Search** filters recipes by title, which has no index: a full scan.
- **Sort by time** orders by `minutes` without an index: a temp B-tree.
- **A recipe's steps** use the index on `steps.recipe_id`: clean.

Run it with `flutter run`, use the app, then tap the round button to open the inspector.
