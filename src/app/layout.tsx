import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "BEKANSI FURNITURE ERP",
  description: "Secure enterprise resource planning for furniture operations",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
