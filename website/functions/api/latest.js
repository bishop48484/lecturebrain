export async function onRequestGet(context) {
  const origin = new URL(context.request.url).origin;
  let manifest = {
    version: "1.0.1",
    release_date: "2026-12-28",
    size_mb: 93.3,
    sha256: "5de3d5a1eaf33872df59cc26edc3710a8cb1ddea7514bacfe1e78eb70ab50a0b",
    download_url: "https://github.com/bishop48484/lecturebrain/releases/download/v1.0.1/LectureBrain_Setup.exe",
    release_page: "https://github.com/bishop48484/lecturebrain/releases/tag/v1.0.1",
    release_notes: ""
  };

  try {
    const assetRes = await context.env.ASSETS.fetch(new Request(`${origin}/version.json`));
    if (assetRes.ok) {
      manifest = await assetRes.json();
    }
  } catch (_) {}

  let downloads = null;
  let stars = null;
  try {
    const ghHeaders = { "User-Agent": "LectureBrain-Site/1.0", "Accept": "application/vnd.github+json" };
    const [relRes, repoRes] = await Promise.all([
      fetch("https://api.github.com/repos/bishop48484/lecturebrain/releases/latest", { headers: ghHeaders }),
      fetch("https://api.github.com/repos/bishop48484/lecturebrain", { headers: ghHeaders })
    ]);
    if (relRes.ok) {
      const rel = await relRes.json();
      if (Array.isArray(rel.assets)) {
        downloads = rel.assets.reduce((acc, a) => acc + (Number(a.download_count) || 0), 0);
      }
    }
    if (repoRes.ok) {
      const repo = await repoRes.json();
      if (typeof repo.stargazers_count === "number") stars = repo.stargazers_count;
    }
  } catch (_) {}

  return new Response(JSON.stringify({ ok: true, ...manifest, downloads, stars }), {
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "public, max-age=300",
      "Access-Control-Allow-Origin": "*"
    }
  });
}