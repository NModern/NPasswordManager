import SwiftUI
import KdbxKit

struct PasswordGeneratorPopover: View {
    let onUse: (String) -> Void

    @State private var length: Double = 20
    @State private var includeUppercase = true
    @State private var includeLowercase = true
    @State private var includeDigits = true
    @State private var includeSymbols = true
    @State private var excludeAmbiguous = true
    @State private var generated = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Generate Password")
                .font(.headline)

            Text(generated)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.1))
                .cornerRadius(6)

            HStack {
                Text("Length: \(Int(length))")
                Slider(value: $length, in: 8...64, step: 1)
            }

            Toggle("Uppercase (A-Z)", isOn: $includeUppercase)
            Toggle("Lowercase (a-z)", isOn: $includeLowercase)
            Toggle("Digits (0-9)", isOn: $includeDigits)
            Toggle("Symbols (!@#$...)", isOn: $includeSymbols)
            Toggle("Exclude ambiguous (0,O,1,l,I)", isOn: $excludeAmbiguous)

            HStack {
                Button("Regenerate") { regenerate() }
                Spacer()
                Button("Use This Password") {
                    onUse(generated)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { regenerate() }
        .onChange(of: length) { _, _ in regenerate() }
        .onChange(of: includeUppercase) { _, _ in regenerate() }
        .onChange(of: includeLowercase) { _, _ in regenerate() }
        .onChange(of: includeDigits) { _, _ in regenerate() }
        .onChange(of: includeSymbols) { _, _ in regenerate() }
        .onChange(of: excludeAmbiguous) { _, _ in regenerate() }
    }

    private func regenerate() {
        var opts = PasswordGeneratorOptions()
        opts.length = Int(length)
        opts.includeUppercase = includeUppercase
        opts.includeLowercase = includeLowercase
        opts.includeDigits = includeDigits
        opts.includeSymbols = includeSymbols
        opts.excludeAmbiguous = excludeAmbiguous
        generated = PasswordGenerator.generate(opts)
    }
}
