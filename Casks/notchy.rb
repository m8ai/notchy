cask "notchy" do
  version "1.0"
  sha256 "c4ad9327c293804dcf628c07c4796686b383787e64ea47824f9fb9b6c3419226"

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
