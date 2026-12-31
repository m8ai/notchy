cask "notchy" do
  version "1.3"
  sha256 "082d792417bba917d111b79344220a3df3c0579f3b55f63589be45cd8b8ef3a5"

  url "https://github.com/m8ai/notchy/releases/download/v#{version}/Notchy-#{version}.dmg"
  name "Notchy"
  desc "Turns the MacBook notch into a panel with handy tools"
  homepage "https://github.com/m8ai/notchy"

  depends_on macos: :sonoma

  app "Notchy.app"

  uninstall quit: "com.m8ai.notchy"

  zap trash: [
    "~/Library/Application Support/Notchy",
    "~/Library/Preferences/com.m8ai.notchy.plist",
  ]

  caveats <<~EOS
    Notchy ist nicht von Apple notarisiert. Blockiert macOS den ersten Start:
    Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“.
  EOS
end
