import SwiftUI

extension View {
    func detailCanvas() -> some View {
        scrollContentBackground(.hidden)
            .background(
                LinearGradient(
                    colors: [AppColors.mist, Color(red: 0.96, green: 0.98, blue: 1)],
                    startPoint: .top, endPoint: .center
                ).ignoresSafeArea()
            )
            .navigationBarTitleDisplayMode(.inline)
            .listSectionSpacing(18)
    }

    func tabCanvas() -> some View {
        detailCanvas()
            .contentMargins(.top, 14, for: .scrollContent)
            .toolbar(.hidden, for: .navigationBar)
    }

    func routePanel(inset: CGFloat = 20) -> some View {
        padding(inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LinearGradient(
                    colors: [AppColors.ink, Color(red: 0.06, green: 0.29, blue: 0.43)],
                    startPoint: .leading, endPoint: .trailing
                )
                .overlay {
                    Canvas { context, size in
                        context.translateBy(x: size.width * 0.91, y: size.height * 0.28)
                        context.rotate(by: .degrees(-32))
                        for index in 1...28 {
                            let radius = CGFloat(index) * 10
                            let rect = CGRect(
                                x: -radius, y: -radius * 0.65,
                                width: 2 * radius, height: radius * 1.3)
                            context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.11)), lineWidth: 1)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

struct TabHeading: View {
    let title: String
    var body: some View {
        Text(title).font(.poppins(.largeTitle, weight: .bold))
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 4)
    }
}

struct SectionHeading: View {
    let title: String
    var body: some View {
        Text(title).font(.poppins(.headline, weight: .semibold))
            .foregroundStyle(AppColors.ink).textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}
