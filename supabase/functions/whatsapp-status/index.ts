const corsHeaders = {
  "Access-Control-Allow-Origin": "https://kassekre-alt.github.io",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Vary": "Origin",
};

function json(body: unknown, status = 200, origin?: string) {
  const headers = new Headers(corsHeaders);
  if (origin === "http://localhost:5500" || origin === "http://127.0.0.1:5500") {
    headers.set("Access-Control-Allow-Origin", origin);
  }
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...Object.fromEntries(headers), "Content-Type": "application/json" },
  });
}

function getPublishableKey(): string | null {
  const legacy = Deno.env.get("SUPABASE_ANON_KEY");
  if (legacy) return legacy;
  try {
    const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}");
    return keys.default ?? Object.values(keys)[0] ?? null;
  } catch {
    return null;
  }
}

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin") ?? undefined;
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        ...corsHeaders,
        "Access-Control-Allow-Origin":
          origin === "http://localhost:5500" || origin === "http://127.0.0.1:5500"
            ? origin
            : "https://kassekre-alt.github.io",
      },
    });
  }
  if (req.method !== "GET") return json({ error: "Method not allowed" }, 405, origin);

  const authorization = req.headers.get("Authorization") ?? "";
  const token = authorization.replace(/^Bearer\s+/i, "");
  const apiKey = getPublishableKey();
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  if (!token || !apiKey || !supabaseUrl) {
    return json({ error: "Unauthorized" }, 401, origin);
  }

  try {
    const authResponse = await fetch(`${supabaseUrl}/auth/v1/user`, {
      headers: { apikey: apiKey, Authorization: `Bearer ${token}` },
    });
    if (!authResponse.ok) return json({ error: "Unauthorized" }, 401, origin);
    const user = await authResponse.json();

    const profileUrl = new URL(`${supabaseUrl}/rest/v1/profiles`);
    profileUrl.searchParams.set("id", `eq.${user.id}`);
    profileUrl.searchParams.set("select", "role");
    profileUrl.searchParams.set("limit", "1");
    const profileResponse = await fetch(profileUrl, {
      headers: { apikey: apiKey, Authorization: `Bearer ${token}` },
    });
    if (!profileResponse.ok) return json({ error: "Unable to verify role" }, 503, origin);
    const profiles = await profileResponse.json();
    if (profiles?.[0]?.role !== "admin") {
      return json({ error: "Admin access required" }, 403, origin);
    }

    const configured = Boolean(
      Deno.env.get("WHATSAPP_ACCESS_TOKEN") &&
      Deno.env.get("WHATSAPP_PHONE_NUMBER_ID")
    );
    return json({
      provider: "meta_whatsapp_cloud_api",
      configured,
      ready: configured,
      message: configured
        ? "Kredensial WhatsApp tersedia. Pengiriman masih menunggu aktivasi fitur."
        : "WhatsApp belum dikonfigurasi. Belum ada pesan yang dikirim.",
    }, 200, origin);
  } catch {
    return json({ error: "Internal server error" }, 500, origin);
  }
});
