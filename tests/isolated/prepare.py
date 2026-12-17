"""Generate test-only copies, never edit the production project or link device I/O."""
from pathlib import Path
import sys
out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
def read(name): return Path(name + '.swift').read_text()
def emit(name, text):
    for forbidden in ('import Network', 'import AV', 'import Audio', 'UserDefaults', 'CodeStore', 'import Security', 'AudioUnit', 'AVAudioSession', 'NWBrowser', 'Client()'):
        assert forbidden not in text, forbidden
    (out / (name + '.swift')).write_text(text)
def splice(text, start, end, new):
    i = text.index(start)
    return text[:i] + new + text[text.index(end, i):]

for name in ['Shared/SampleBuffer', 'Shared/LevelMeter', 'Shared/Theme', 'Shared/DesignTokens', 'iOS/LevelBars']:
    emit(Path(name).name, read(name))
wire = read('Shared/AudioLink').replace('import Network', '').replace('NWConnection','FakeLink')
emit('Wire', wire + '\nenum Message { static let size = 9 }\n')
mac = read('Mac/MacAudio').replace('import Network', 'import Combine').replace('NWConnection', 'FakeLink')
mac = splice(mac, '    @Published var allowed', '    @Published private(set) var request', '    @Published var allowed = true { didSet { apply() } }\n')
emit('MacAudio', mac)
phone = read('iOS/PhoneAudio').split('/// With the microphone:')[0]
phone = 'import Foundation\nimport Combine\n' + phone[phone.index('final class PhoneAudio'):]
phone = splice(phone, '    init() {', '    // MARK: Connection', '')
phone = splice(phone, '        let session =', '        let sender = sender', '')
phone = phone.replace('        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)', '')
phone = phone.replace('NWConnection','FakeLink').replace('AVAudioApplication.requestRecordPermission','FakePermission.reply')
emit('PhoneAudio', phone)
# Observe the arguments SwiftUI actually receives. Leave all action and state expressions intact.
ui = read('iOS/AudioViews')
for before, after in [('Status(on:', 'observedStatus(title, on:'), ('Button((isOn ?', 'observedButton(title, (isOn ?'), ('Button(isMuted ?', 'observedMute(title, isMuted ?')]:
    assert ui.count(before) == 1
    ui = ui.replace(before, after)
emit('AudioViews', ui)
