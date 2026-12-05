// Evaluated per request so that version and uptime reflect the running container.
export const dynamic = "force-dynamic";

export interface HealthPayload {
  status: "ok";
  version: string;
  uptimeSeconds: number;
}

export function buildHealth(
  env: Record<string, string | undefined> = process.env,
  uptimeSeconds: number = process.uptime(),
): HealthPayload {
  return {
    status: "ok",
    version: env.APP_VERSION ?? "dev",
    uptimeSeconds: Math.floor(uptimeSeconds),
  };
}

export function GET(): Response {
  return Response.json(buildHealth(), { headers: { "Cache-Control": "no-store" } });
}
