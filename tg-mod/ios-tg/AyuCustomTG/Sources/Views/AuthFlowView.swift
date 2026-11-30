import CoreImage.CIFilterBuiltins
import SwiftUI
import TDLibKit
import UIKit

struct AuthFlowView: View {
    @ObservedObject var tg: TelegramService

    @State private var apiIdInput = ""
    @State private var apiHashInput = ""
    @State private var phoneInput = ""
    @State private var codeInput = ""
    @State private var passwordInput = ""
    @State private var firstNameInput = ""
    @State private var lastNameInput = ""

    private let context = CIContext()
    private let qrFilter = CIFilter.qrCodeGenerator()

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [tg.config.bgTopColor, tg.config.bgBottomColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 22) {
                        headerBanner

                        if tg.needsApiSetup {
                            apiSetupCard
                        } else {
                            authStepCard
                        }

                        if let err = tg.authError {
                            Text(err)
                                .font(.footnote.weight(.medium))
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                    }
                    .padding(22)
                }
            }
            .navigationTitle("AyuCustomTG")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                apiIdInput = tg.apiIdText
                apiHashInput = tg.apiHashText
            }
        }
        .preferredColorScheme(.dark)
    }

    private var headerBanner: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(tg.config.accentColor.opacity(0.18))
                    .frame(width: 84, height: 84)
                Image(systemName: "paperplane.circle.fill")
                    .font(.system(size: 54))
                    .foregroundColor(tg.config.accentColor)
            }
            Text("AyuCustomTG")
                .font(.title.bold())
                .foregroundColor(.white)
            Text("TDLib + Ghost Mode + Anti-Delete + NFT Showcase")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 18)
    }

    private var apiSetupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Шаг 1. Ключи Telegram API")
                .font(.headline)
            Text("Получите api_id и api_hash на my.telegram.org — они сохраняются локально только на вашем iPhone.")
                .font(.caption)
                .foregroundColor(.secondary)

            TextField("API ID (например 12345678)", text: $apiIdInput)
                .keyboardType(.numberPad)
                .padding(12)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

            TextField("API Hash (32 символа)", text: $apiHashInput)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(12)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

            Button {
                tg.saveApiCredentials(apiIdStr: apiIdInput, apiHash: apiHashInput)
            } label: {
                Text("Подключить TDLib")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(tg.config.accentColor, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundColor(.black)
            }
        }
        .padding(18)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private var authStepCard: some View {
        VStack(spacing: 16) {
            switch tg.authState {
            case .authorizationStateWaitPhoneNumber, .none:
                VStack(alignment: .leading, spacing: 12) {
                    Text("Вход в Telegram")
                        .font(.headline)
                    TextField("+7 999 000 00 00", text: $phoneInput)
                        .keyboardType(.phonePad)
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                    Button {
                        Task { await tg.submitPhone(phoneInput) }
                    } label: {
                        buttonLabel("Получить код")
                    }

                    Button {
                        Task { await tg.requestQrLogin() }
                    } label: {
                        Text("Войти по QR-коду")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .foregroundColor(tg.config.accentColor)
                }

            case .authorizationStateWaitOtherDeviceConfirmation(let qr):
                VStack(spacing: 14) {
                    Text("Отсканируй в основном Telegram")
                        .font(.headline)
                    Text("Настройки → Устройства → Подключить устройство")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let img = makeQRImage(from: qr.link) {
                        Image(uiImage: img)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 210, height: 210)
                            .padding(14)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
                    }
                }

            case .authorizationStateWaitCode:
                VStack(alignment: .leading, spacing: 12) {
                    Text("Введите код из Telegram / SMS")
                        .font(.headline)
                    TextField("Код подтверждения", text: $codeInput)
                        .keyboardType(.numberPad)
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                    Button {
                        Task { await tg.submitCode(codeInput) }
                    } label: {
                        buttonLabel("Подтвердить код")
                    }
                }

            case .authorizationStateWaitPassword(let pw):
                VStack(alignment: .leading, spacing: 12) {
                    Text("Облачный пароль (2FA)")
                        .font(.headline)
                    if !pw.passwordHint.isEmpty {
                        Text("Подсказка: \(pw.passwordHint)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    SecureField("Пароль", text: $passwordInput)
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                    Button {
                        Task { await tg.submitPassword(passwordInput) }
                    } label: {
                        buttonLabel("Войти")
                    }
                }

            case .authorizationStateWaitRegistration:
                VStack(alignment: .leading, spacing: 12) {
                    Text("Регистрация аккаунта")
                        .font(.headline)
                    TextField("Имя", text: $firstNameInput)
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    TextField("Фамилия", text: $lastNameInput)
                        .padding(12)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    Button {
                        Task { await tg.registerAccount(firstName: firstNameInput, lastName: lastNameInput) }
                    } label: {
                        buttonLabel("Создать профиль")
                    }
                }

            default:
                ProgressView("Подключение к серверам Telegram...")
                    .tint(tg.config.accentColor)
                    .padding(24)
            }

            Button("Сменить API ID / Hash") {
                tg.resetApiCredentials()
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding(18)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func buttonLabel(_ title: String) -> some View {
        HStack {
            if tg.authLoading {
                ProgressView().tint(.black)
            } else {
                Text(title).font(.headline)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 13)
        .background(tg.config.accentColor, in: RoundedRectangle(cornerRadius: 14))
        .foregroundColor(.black)
    }

    private func makeQRImage(from text: String) -> UIImage? {
        qrFilter.message = Data(text.utf8)
        guard let output = qrFilter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
