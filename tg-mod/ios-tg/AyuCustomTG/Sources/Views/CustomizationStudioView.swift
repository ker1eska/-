import SwiftUI

struct CustomizationStudioView: View {
    @ObservedObject var tg: TelegramService
    var onLockToGame: (() -> Void)? = nil
    @State private var previewPop = false
    @State private var newPinInput = ""
    @State private var pinFeedback: String?

    private func update(_ block: (inout AyuModConfigModel) -> Void) {
        var next = tg.config
        block(&next)
        withAnimation(next.springAnimation) {
            tg.saveConfig(next)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("👻 AyuGram Ghost Mode") {
                    Toggle("Не отправлять «Прочитано»", isOn: binding(\.ghostDontReadMessages))
                    Toggle("Скрывать «печатает...»", isOn: binding(\.ghostDontSendTyping))
                    Toggle("Скрывать статус «в сети»", isOn: binding(\.ghostHideOnline))
                    Toggle("Не отмечать просмотр сторис", isOn: binding(\.ghostDontReadStories))
                    Toggle("Читать автоматически при ответе", isOn: binding(\.ghostReadOnReply))
                }

                Section("🛡 Сохранение и Анти-удаление") {
                    Toggle("Анти-удаление сообщений", isOn: binding(\.antiDelete))
                    Toggle("История правок сообщений", isOn: binding(\.saveEditHistory))
                    Toggle("Сохранять TTL и защищённые медиа", isOn: binding(\.saveTtlMedia))
                }

                Section("🎨 Пресеты оформления") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(ThemePreset.all) { preset in
                                Button {
                                    update { $0.applyPreset(preset) }
                                } label: {
                                    VStack(spacing: 6) {
                                        Circle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color(hex: preset.accentHex), Color(hex: preset.bgTopHex)],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 40, height: 40)
                                            .overlay(
                                                Circle().stroke(
                                                    tg.config.themePreset == preset.name ? .white : .clear,
                                                    lineWidth: 2.5
                                                )
                                            )
                                        Text(preset.name)
                                            .font(.caption2)
                                            .foregroundColor(.white)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                Section("🎨 Цвета интерфейса") {
                    ColorPicker("Акцент интерфейса", selection: colorBinding(\.accentHex))
                    ColorPicker("Фон верх", selection: colorBinding(\.bgTopHex))
                    ColorPicker("Фон низ", selection: colorBinding(\.bgBottomHex))
                    ColorPicker("Свои пузыри (верх)", selection: colorBinding(\.outgoingTopHex))
                    ColorPicker("Свои пузыри (низ)", selection: colorBinding(\.outgoingBottomHex))
                    ColorPicker("Текст своих пузырей", selection: colorBinding(\.outgoingTextHex))
                    ColorPicker("Чужие пузыри", selection: colorBinding(\.incomingBgHex))
                    ColorPicker("Текст чужих пузырей", selection: colorBinding(\.incomingTextHex))
                }

                Section("📐 Геометрия и шрифт") {

                    VStack(alignment: .leading) {
                        Text("Скругление пузырей: \(Int(tg.config.bubbleRadius))")
                            .font(.caption)
                        Slider(value: binding(\.bubbleRadius), in: 4...26, step: 1)
                    }

                    VStack(alignment: .leading) {
                        Text("Форма аватаров (сквиркл ↔ круг): \(Int(tg.config.avatarRadiusRatio * 100))%")
                            .font(.caption)
                        Slider(value: binding(\.avatarRadiusRatio), in: 0.16...0.5, step: 0.02)
                    }

                    VStack(alignment: .leading) {
                        Text("Размер шрифта сообщений: \(tg.config.fontSize, specifier: "%.1f")")
                            .font(.caption)
                        Slider(value: binding(\.fontSize), in: 12...22, step: 0.5)
                    }

                    VStack(alignment: .leading) {
                        Text("Прозрачность пузырей: \(Int(tg.config.bubbleGlassOpacity * 100))%")
                            .font(.caption)
                        Slider(value: binding(\.bubbleGlassOpacity), in: 0.55...1.0, step: 0.02)
                    }

                    Toggle("Компактный список чатов", isOn: binding(\.compactChatList))
                }

                Section("✨ Студия анимаций (живое превью)") {
                    liveAnimationPreview

                    VStack(alignment: .leading) {
                        Text("Скорость анимаций: \(tg.config.animSpeed, specifier: "%.2fx")")
                            .font(.caption)
                        Slider(value: binding(\.animSpeed), in: 0.35...2.4, step: 0.05)
                    }

                    VStack(alignment: .leading) {
                        Text("Отклик пружины: \(tg.config.springResponse, specifier: "%.2f")")
                            .font(.caption)
                        Slider(value: binding(\.springResponse), in: 0.15...0.75, step: 0.02)
                    }

                    VStack(alignment: .leading) {
                        Text("Упругость (Damping): \(tg.config.springDamping, specifier: "%.2f")")
                            .font(.caption)
                        Slider(value: binding(\.springDamping), in: 0.45...1.0, step: 0.02)
                    }

                    Picker("Анимация сообщений", selection: binding(\.messageAnim)) {
                        Text("Slide + Pop").tag("slide_pop")
                        Text("Scale + Fade").tag("scale_fade")
                        Text("Rise").tag("blur_rise")
                        Text("Snappy").tag("snappy")
                        Text("Без анимации").tag("none")
                    }

                    Picker("Анимация NFT-подарков", selection: binding(\.giftAnim)) {
                        Text("Holo Orbit").tag("holo_orbit")
                        Text("Sparkle Pulse").tag("sparkle_pulse")
                        Text("Tilt Float").tag("tilt_float")
                        Text("Спокойная").tag("calm")
                    }

                    Toggle("Пружина вкладок", isOn: binding(\.tabBounce))
                }

                Section("🪪 Визуальный профиль (локально)") {
                    Toggle("Подмена номера визуально", isOn: binding(\.customPhoneEnabled))
                    TextField("Визуальный номер", text: binding(\.customPhone))
                    Toggle("Локальный значок Premium", isOn: binding(\.localPremiumBadge))
                    Toggle("Локальная галочка верификации", isOn: binding(\.localVerifiedBadge))
                    TextField("Эмодзи-статус", text: binding(\.customEmojiStatus))
                    Toggle("Локальное био профиля", isOn: binding(\.customBioOverrideEnabled))
                    if tg.config.customBioOverrideEnabled {
                        TextField("Текст био", text: binding(\.customBio))
                    }
                }

                Section("🔒 Скрытый вход (Красная машинка)") {
                    SecureField("Новый код (4–12 цифр, базовый 210910)", text: $newPinInput)
                        .keyboardType(.numberPad)
                    Button("Сохранить новый код") {
                        if tg.updateGamePin(newPinInput) {
                            pinFeedback = "Код обновлён"
                            newPinInput = ""
                        } else {
                            pinFeedback = "Введите 4–12 цифр"
                        }
                    }
                    if let pinFeedback {
                        Text(pinFeedback)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if let onLockToGame {
                        Button("Скрыть в игру «Машинки»") {
                            onLockToGame()
                        }
                    }
                }

                Section("Аккаунт") {
                    Button("Выйти из Telegram", role: .destructive) {
                        Task { await tg.logOut() }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(
                LinearGradient(
                    colors: [tg.config.bgTopColor, tg.config.bgBottomColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var liveAnimationPreview: some View {
        VStack(spacing: 10) {
            HStack {
                Spacer()
                Text(previewPop ? "Пружина + стиль в деле ✨" : "Нажми «Тест» для проверки")
                    .font(.system(size: tg.config.fontSize))
                    .foregroundColor(tg.config.outgoingTextColor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        LinearGradient(
                            colors: [tg.config.outgoingTopColor, tg.config.outgoingBottomColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .opacity(tg.config.bubbleGlassOpacity)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: CGFloat(tg.config.bubbleRadius), style: .continuous))
                    .scaleEffect(previewPop ? 1.04 : 0.94)
                    .offset(y: previewPop ? -2 : 2)
            }

            Button("Тест анимации") {
                withAnimation(tg.config.springAnimation) {
                    previewPop.toggle()
                }
            }
            .font(.caption.bold())
            .foregroundColor(tg.config.accentColor)
        }
        .padding(.vertical, 6)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<AyuModConfigModel, T>) -> Binding<T> {
        Binding(
            get: { tg.config[keyPath: keyPath] },
            set: { newValue in
                update { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func colorBinding(_ keyPath: WritableKeyPath<AyuModConfigModel, String>) -> Binding<Color> {
        Binding(
            get: { Color(hex: tg.config[keyPath: keyPath]) },
            set: { newColor in
                update { $0[keyPath: keyPath] = newColor.toHex() }
            }
        )
    }
}
