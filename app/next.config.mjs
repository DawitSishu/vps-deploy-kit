/** @type {import('next').NextConfig} */
const nextConfig = {
  // Emit a self-contained server (server.js + only the node_modules it needs) so the
  // runtime image does not need the full dependency tree.
  output: "standalone",
  poweredByHeader: false,
};

export default nextConfig;
