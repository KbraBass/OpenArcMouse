import SwiftUI
import AppKit

public struct AboutView: View {
    @State private var showingLicenseModal = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    private var buildNumber: String? {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String
    }

    private var versionText: String {
        if let build = buildNumber, !build.isEmpty {
            return "Version \(appVersion) (\(build))"
        }
        return "Version \(appVersion)"
    }

    private let mitLicenseText = """
    MIT License

    Copyright (c) 2026 Alexandre Silva

    Permission is hereby granted, free of charge, to any person obtaining a copy \
    of this software and associated documentation files (the "Software"), to deal \
    in the Software without restriction, including without limitation the rights \
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
    copies of the Software, and to permit persons to whom the Software is \
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all \
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR \
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, \
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER \
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, \
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE \
    SOFTWARE.
    """

    public init() {}

    public var body: some View {
        VStack(spacing: 16) {
            Spacer().frame(height: 6)

            // App Icon — the official bundle icon in both light and dark mode.
            // (Keying this off the SwiftUI color scheme was unreliable inside
            // a plain NSWindow and caused the wrong-mode icon to be shown.)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)

            // App Name & Version
            VStack(spacing: 4) {
                Text("OpenArcMouse")
                    .font(.title2)
                    .fontWeight(.bold)

                Text(versionText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Text("Native macOS driver and gesture engine for Microsoft Arc Mouse.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 28)

            Divider()
                .padding(.horizontal, 24)

            // Links
            VStack(spacing: 8) {
                Button(action: {
                    if let url = URL(string: "https://github.com/KbraBass/OpenArcMouse") {
                        NSWorkspace.shared.open(url)
                    }
                }) {
                    Label("View on GitHub", systemImage: "link")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
                .foregroundColor(.blue)

                Button(action: { showingLicenseModal = true }) {
                    Text("View License")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
            }

            .sheet(isPresented: $showingLicenseModal) {
                LicenseView(licenseText: mitLicenseText, isPresented: $showingLicenseModal)
            }
        }
        .frame(minWidth: 320, maxWidth: 400)
        .padding(16)
    }
}

// MARK: - License View

private struct LicenseView: View {
    let licenseText: String
    @Binding var isPresented: Bool

    var body: some View {
        VStack(spacing: 12) {
            Text("MIT License")
                .font(.headline)

            Divider()

            TextEditor(text: .constant(licenseText))
                .font(.system(.body, design: .monospaced))
                .frame(minWidth: 400, minHeight: 300)

            Divider()

            HStack {
                Spacer()
                Button("Close") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal)
        }
        .padding()
    }
}
