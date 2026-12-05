export const dynamic = "force-dynamic";

export default function Home() {
  const version = process.env.APP_VERSION ?? "dev";

  return (
    <main>
      <h1>vps-deploy-kit sample app</h1>
      <p>
        If you can read this over HTTPS on your own domain, the Terraform, Docker Compose, Nginx and
        GitHub Actions pieces are working together.
      </p>
      <p>
        Running version: <code>{version}</code>
      </p>
      <p>
        Health endpoint: <a href="/api/health">/api/health</a>
      </p>
    </main>
  );
}
