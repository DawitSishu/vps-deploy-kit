import type { ReactNode } from "react";

export const metadata = {
  title: "vps-deploy-kit sample app",
  description: "A minimal Next.js app used to exercise the deployment kit.",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body style={{ fontFamily: "system-ui, sans-serif", margin: "3rem auto", maxWidth: 640 }}>
        {children}
      </body>
    </html>
  );
}
