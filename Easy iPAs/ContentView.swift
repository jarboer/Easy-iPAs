import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                Text("Hello, world!")
                    .font(.title)
                    .fontDesign(.monospaced)
                    .bold()
                    .padding()
                
                ZStack {
                    Image(systemName: "circle.fill")
                        .foregroundStyle(.blue)
                    
                    Image(systemName: "globe.americas.fill")
                        .foregroundStyle(.green)
                }
                .font(.system(size: 64))
                .symbolColorRenderingMode(.gradient)
            }
            .navigationTitle("Easy iPAs")
        }
    }
}

#Preview {
    ContentView()
}
