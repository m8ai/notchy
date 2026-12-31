cask "notchy" do
  version "1.1"
  sha256 "8f0e90efb957dd629d3a59266b2326265c01de07b4b8ceb33bbce553a347d74e"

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
