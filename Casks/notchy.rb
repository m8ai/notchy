cask "notchy" do
  version "1.4"
  sha256 "a5d8e434abaf57401f29d57af2edea4704a587df5d7a1ec63addc49d681ad726"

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
