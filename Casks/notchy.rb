cask "notchy" do
  version "1.2"
  sha256 "3f4ad12ebd0f13c1e54d06121cc58dac30f7c0031e8588ae0fc8c7742ce98369"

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
