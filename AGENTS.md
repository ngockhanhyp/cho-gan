# Passy deployments

Implement and deploy requested product changes on the `staging` branch first. It serves the web preview at `https://passy.id.vn/test/`. Update `main` for a product change only when the owner explicitly asks to apply it to the official site.

Both frontends use production Supabase and real accounts. A write from either UI affects both. Keep database migrations and other shared backend changes out of production until the owner approves their release. Use a separate disposable backend when testing incompatible schema or data changes.
