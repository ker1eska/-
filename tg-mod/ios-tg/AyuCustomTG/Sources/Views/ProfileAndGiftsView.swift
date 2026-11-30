import SwiftUI
import TDLibKit

struct ProfileAndGiftsView: View {
    @ObservedObject var tg: TelegramService

    @State private var showGiftCatalog = false
    @State private var showPhoneEditor = false
    @State private var selectedGift: VisualNftGiftModel?
    @State private var tempPhone = ""

    private var displayedPhone: String {
        if tg.config.customPhoneEnabled && !tg.config.customPhone.isEmpty {
            return tg.config.customPhone
        }
        let raw = tg.me?.phoneNumber ?? ""
        return raw.isEmpty ? "Не задан" : "+\(raw)"
    }

    private var displayName: String {
        guard let me = tg.me else { return "Профиль" }
        let full = "\(me.firstName) \(me.lastName)".trimmingCharacters(in: .whitespaces)
        return full.isEmpty ? "Telegram User" : full
    }

    private var usernameText: String {
        if let uname = tg.me?.usernames?.activeUsernames.first, !uname.isEmpty {
            return "@\(uname)"
        }
        return "@local_profile"
    }

    private var combinedGifts: [VisualNftGiftModel] {
        var list = tg.config.visualGifts
        for rg in tg.realGifts {
            if case .sentGiftUpgraded(let upg) = rg.gift {
                let g = upg.gift
                list.append(VisualNftGiftModel(
                    id: "real_\(rg.receivedGiftId)",
                    title: g.title,
                    symbol: "🎁",
                    number: UInt32(max(0, g.number)),
                    totalSupply: UInt32(max(1, g.totalUpgradedCount)),
                    modelName: g.model.name,
                    backdropName: g.backdrop.name,
                    rarityPermille: 10,
                    centerHex: String(format: "#%06X", g.backdrop.colors.centerColor & 0xFFFFFF),
                    edgeHex: String(format: "#%06X", g.backdrop.colors.edgeColor & 0xFFFFFF),
                    accentHex: String(format: "#%06X", g.backdrop.colors.symbolColor & 0xFFFFFF),
                    pinned: rg.isPinned
                ))
            }
        }
        return list
    }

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
                    VStack(spacing: 18) {
                        profileHeroCard

                        infoSection

                        giftsSection
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Профиль и NFT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showGiftCatalog = true
                    } label: {
                        Label("Добавить NFT", systemImage: "plus.circle.fill")
                            .foregroundColor(tg.config.accentColor)
                    }
                }
            }
            .sheet(isPresented: $showGiftCatalog) {
                GiftCatalogSheet(tg: tg)
            }
            .sheet(item: $selectedGift) { gift in
                GiftDetailSheet(
                    gift: gift,
                    accent: tg.config.accentColor,
                    canRemove: !gift.id.hasPrefix("real_"),
                    onRemove: {
                        var next = tg.config
                        next.visualGifts.removeAll { $0.id == gift.id }
                        withAnimation(tg.config.springAnimation) {
                            tg.saveConfig(next)
                        }
                    }
                )
            }
            .alert("Визуальный номер", isPresented: $showPhoneEditor) {
                TextField("+888 0777 0001", text: $tempPhone)
                Button("Включить и сохранить") {
                    var next = tg.config
                    next.customPhoneEnabled = true
                    next.customPhone = tempPhone
                    tg.saveConfig(next)
                }
                Button("Вернуть реальный номер") {
                    var next = tg.config
                    next.customPhoneEnabled = false
                    tg.saveConfig(next)
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Отображается локально только на вашем устройстве.")
            }
        }
    }

    private var profileHeroCard: some View {
        let avatarPath = tg.me?.profilePhoto?.small.id.flatMap { tg.filePaths[$0] }
        let ratio = CGFloat(tg.config.avatarRadiusRatio)

        return VStack(spacing: 12) {
            ZStack {
                if let topGift = combinedGifts.first {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: topGift.centerHex).opacity(0.45), .clear],
                                center: .center,
                                startRadius: 10,
                                endRadius: 95
                            )
                        )
                        .frame(width: 170, height: 170)
                }

                ChatAvatarView(
                    title: displayName,
                    fileId: tg.me?.profilePhoto?.small.id,
                    filePath: avatarPath,
                    accent: tg.config.accentColor,
                    size: 92,
                    cornerRadius: 92 * ratio
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 92 * ratio, style: .continuous)
                        .stroke(tg.config.accentColor.opacity(0.8), lineWidth: 2)
                )
            }

            HStack(spacing: 6) {
                Text(displayName)
                    .font(.title2.bold())
                    .foregroundColor(.white)

                if tg.config.localPremiumBadge || (tg.me?.isPremium == true) {
                    Image(systemName: "star.circle.fill")
                        .foregroundColor(tg.config.accentColor)
                }
                if tg.config.localVerifiedBadge {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(.blue)
                }
                if !tg.config.customEmojiStatus.isEmpty {
                    Text(tg.config.customEmojiStatus)
                }
            }

            Text(usernameText)
                .font(.subheadline)
                .foregroundColor(.secondary)

            if tg.config.customBioOverrideEnabled && !tg.config.customBio.isEmpty {
                Text(tg.config.customBio)
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22))
    }

    private var infoSection: some View {
        VStack(spacing: 0) {
            Button {
                tempPhone = tg.config.customPhone
                showPhoneEditor = true
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(displayedPhone)
                                .font(.body.weight(.semibold))
                                .foregroundColor(.white)
                            if tg.config.customPhoneEnabled {
                                Text("ВИЗУАЛЬНЫЙ")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(tg.config.accentColor.opacity(0.25), in: Capsule())
                                    .foregroundColor(tg.config.accentColor)
                            }
                        }
                        Text("Нажмите, чтобы изменить визуальный номер")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "pencil.circle.fill")
                        .font(.title3)
                        .foregroundColor(tg.config.accentColor)
                }
                .padding(14)
            }
        }
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))
    }

    private var giftsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Коллекционные подарки / NFT")
                    .font(.headline)
                    .foregroundColor(.white)
                Spacer()
                Button("+ Добавить") {
                    showGiftCatalog = true
                }
                .font(.caption.bold())
                .foregroundColor(tg.config.accentColor)
            }

            if combinedGifts.isEmpty {
                Text("Пока нет подарков. Нажмите «+ Добавить», чтобы примерить коллекционные NFT-подарки.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16))
            } else {
                let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(combinedGifts) { gift in
                        NftGiftCardView(
                            gift: gift,
                            animStyle: tg.config.giftAnim,
                            animSpeed: tg.config.animSpeed
                        )
                        .onTapGesture {
                            selectedGift = gift
                        }
                    }
                }
            }
        }
    }
}

struct NftGiftCardView: View {
    let gift: VisualNftGiftModel
    let animStyle: String
    let animSpeed: Double

    @State private var phase = false

    var body: some View {
        let dur = max(0.7, 2.2 / max(0.3, animSpeed))

        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [Color(hex: gift.centerHex), Color(hex: gift.edgeHex)],
                        center: phase && animStyle == "holo_orbit" ? .topTrailing : .center,
                        startRadius: 8,
                        endRadius: 120
                    )
                )

            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(hex: gift.accentHex).opacity(phase ? 0.9 : 0.35),
                            .white.opacity(0.25),
                            Color(hex: gift.accentHex).opacity(0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.4
                )

            VStack(spacing: 6) {
                HStack {
                    Text("#\(gift.number)")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.38), in: Capsule())
                        .foregroundColor(.white)
                    Spacer()
                    Text("\(Double(gift.rarityPermille) / 10.0, specifier: "%.1f")%")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(Color(hex: gift.accentHex))
                }

                Text(gift.symbol)
                    .font(.system(size: 46))
                    .scaleEffect(scaleAmount)
                    .rotationEffect(.degrees(rotationAmount))
                    .offset(y: floatOffset)
                    .shadow(color: Color(hex: gift.accentHex).opacity(0.65), radius: phase ? 14 : 5)

                Text(gift.title)
                    .font(.subheadline.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(gift.modelName)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.72))
                    .lineLimit(1)
            }
            .padding(12)
        }
        .frame(height: 154)
        .onAppear {
            guard animStyle != "calm" else { return }
            withAnimation(.easeInOut(duration: dur).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
    }

    private var scaleAmount: CGFloat {
        switch animStyle {
        case "sparkle_pulse": return phase ? 1.12 : 0.94
        case "holo_orbit": return phase ? 1.06 : 0.98
        default: return 1.0
        }
    }

    private var rotationAmount: Double {
        switch animStyle {
        case "tilt_float": return phase ? 5.0 : -5.0
        case "holo_orbit": return phase ? 3.0 : -3.0
        default: return 0
        }
    }

    private var floatOffset: CGFloat {
        switch animStyle {
        case "tilt_float", "holo_orbit": return phase ? -4 : 4
        default: return 0
        }
    }
}

private struct GiftCatalogSheet: View {
    @ObservedObject var tg: TelegramService
    @Environment(\.dismiss) private var dismiss

    @State private var customTitle = ""
    @State private var customSymbol = "👑"
    @State private var customNumber = "777"
    @State private var customCenter = Color.purple
    @State private var customEdge = Color.black

    var body: some View {
        NavigationStack {
            List {
                Section("Создать свой визуальный NFT-подарок") {
                    TextField("Название (например Crown Pepe)", text: $customTitle)
                    HStack {
                        TextField("Эмодзи", text: $customSymbol)
                        TextField("Номер #", text: $customNumber)
                            .keyboardType(.numberPad)
                    }
                    ColorPicker("Основной цвет фона", selection: $customCenter)
                    ColorPicker("Край градиента", selection: $customEdge)

                    Button("Добавить свой NFT") {
                        let title = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let num = UInt32(customNumber) ?? 1
                        let gift = VisualNftGiftModel(
                            id: "custom_\(UUID().uuidString.prefix(8))",
                            title: title.isEmpty ? "Custom Relic" : title,
                            symbol: customSymbol.isEmpty ? "🎁" : customSymbol,
                            number: num,
                            totalSupply: 1000,
                            modelName: "Custom Edition",
                            backdropName: "Studio Gradient",
                            rarityPermille: 1,
                            centerHex: customCenter.toHex(),
                            edgeHex: customEdge.toHex(),
                            accentHex: customCenter.toHex(),
                            pinned: true
                        )
                        var next = tg.config
                        next.visualGifts.insert(gift, at: 0)
                        tg.saveConfig(next)
                        dismiss()
                    }
                    .foregroundColor(tg.config.accentColor)
                }

                Section("Готовые коллекции Telegram StarGifts") {
                    ForEach(GiftTemplate.catalog) { tmpl in
                        Button {
                            var next = tg.config
                            next.visualGifts.insert(tmpl.toModel(), at: 0)
                            tg.saveConfig(next)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Text(tmpl.symbol)
                                    .font(.title2)
                                    .frame(width: 40, height: 40)
                                    .background(Color(hex: tmpl.centerHex).opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading) {
                                    Text(tmpl.title)
                                        .font(.subheadline.bold())
                                        .foregroundColor(.white)
                                    Text("\(tmpl.modelName) • #\(tmpl.defaultNumber)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle")
                                    .foregroundColor(tg.config.accentColor)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Каталог NFT-подарков")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct GiftDetailSheet: View {
    let gift: VisualNftGiftModel
    let accent: Color
    let canRemove: Bool
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                NftGiftCardView(gift: gift, animStyle: "holo_orbit", animSpeed: 1.0)
                    .frame(width: 220)

                VStack(spacing: 8) {
                    LabeledContent("Коллекция", value: gift.title)
                    LabeledContent("Номер", value: "#\(gift.number) из \(gift.totalSupply)")
                    LabeledContent("Модель", value: gift.modelName)
                    LabeledContent("Фон", value: gift.backdropName)
                    LabeledContent("Редкость", value: String(format: "%.1f%%", Double(gift.rarityPermille) / 10.0))
                }
                .padding()
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

                if canRemove {
                    Button("Убрать с витрины профиля", role: .destructive) {
                        onRemove()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }

                Spacer()
            }
            .padding(20)
            .navigationTitle("Коллекционный подарок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundColor(accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
