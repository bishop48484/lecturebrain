export async function onRequestGet(context) {
  const origin = new URL(context.request.url).origin;
  let target = "https://github.com/bishop48484/lecturebrain/releases/latest";
  try {
    const res = await context.env.ASSETS.fetch(new Request(`${origin}/version.json`));
    if (res.ok) {
      const data = await res.json();
      if (typeof data.download_url === "string" && data.download_url.startsWith("https://github.com/bishop48484/lecturebrain/")) {
        target = data.download_url;
      }
    }
  } catch (_) {}
  return Response.redirect(target, 302);
}