import Foundation

/// Your Supabase project URL and anon/publishable key — both are meant to be
/// embedded in client code (the anon key is public by design, protected by
/// RLS, not a secret like the service_role key in server/.env). Fill these
/// in from Project Settings -> API in the Supabase dashboard.
enum SupabaseConfig {
    static let projectURL = URL(string: "https://kpscwhlqfijevabrembe.supabase.co")!
    static let anonKey =
        "sb_publishable_0ECr1m24hK3jNfjqr04hxQ_zbV1g1Br"
}
