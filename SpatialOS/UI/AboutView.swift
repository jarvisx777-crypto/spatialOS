import SwiftUI

struct AboutView: View {
    var body: some View {
        Form {
            Section("Head tracking") {
                Text("Spatial OS follows the direction you look. It can't detect leaning or walking, because a phone headset has no position sensors. The view may slowly drift sideways; recenter to fix it.")
            }
            Section("Safety") {
                Text("Stay seated or keep the space around you clear. Take the headset off if you feel unwell or the phone gets hot.")
            }
            Section("Privacy") {
                Text("Motion data and camera frames are processed on this phone. Frames are never saved or uploaded, and the camera stops when you leave VR or turn hand tracking off.")
            }
            Section("Credits") {
                Text("Surroundings and floor textures: Poly Haven, CC0.")
                Text("Icons: Tabler Icons by Paweł Kuna, MIT License.")
                if let url = URL(string: "https://github.com/tabler/tabler-icons/blob/main/LICENSE") {
                    Link("View license", destination: url)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
