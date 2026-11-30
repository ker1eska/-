import SwiftUI
import TDLibKit
import UIKit

struct ProfileAndGiftsView: View {
    @ObservedObject var tg: TelegramService

    @State private var showGiftExplorer = false
    @State private var showPhoneEditor = false
    @State private var selectedGift: VisualNftGiftModel?
    @State private var tempPhone = ""
    @State private var giftFilterTab = 0 // 0 = All, 1 = NFT only

    private var displayedPhone: String {
        if tg.config.customPhoneEnabled && !tg.config.customPhone.isEmpty {
            return tg.config.customPhone
        }
        let raw = tg.me?.phoneNumber ?? ""
        return raw.isEmpty ? "Скрыт" : "+\(raw)"
    }

    private var displayName: String {
        guard let me = tg.me else { return "Профиль" }
        let full = "\(me.firstName) \(me.lastName)".trimmingCharacters(in: .whitespaces)
        return full.isEmpty ? "Telegram" : full
    }

    private var usernameText: String {
        if let uname = tg.me?.usernames?.activeUsernames.first, !uname.isEmpty {
            return "@\(uname)"
        }
        return "не указано"
    }

    private var bioText: String {
        if tg.config.customBioOverrideEnabled && !tg.config.customBio.isEmpty {
            return tg.config.customBio
        }
        if let me = tg.me, let bio = tg.userFullInfos[me.id]?.bio?.text, !bio.isEmpty {
            return bio
        }
        return ""
    }

    private var combinedGifts: [VisualNftGiftModel] {
        var list = tg.config.visualGifts
        for rg in tg.realGifts {
            switch rg.gift {
            case .sentGiftUpgraded(let upg):
                let g = upg.gift
                let st = g.model.sticker
                let path = tg.filePaths[st.sticker.id]
                    ?? (st.sticker.local.isDownloadingCompleted ? st.sticker.local.path : "")
                let sym = g.symbol.sticker
                let symPath = tg.filePaths[sym.sticker.id]
                    ?? (sym.sticker.local.isDownloadingCompleted ? sym.sticker.local.path : "")
                list.append(VisualNftGiftModel(
                    id: "real_\(rg.receivedGiftId)",
                    slug: g.name,
                    title: g.title,
                    symbol: sym.emoji.isEmpty ? "🎁" : sym.emoji,
                    number: UInt32(max(1, g.number)),
                    totalSupply: UInt32(max(1, g.totalUpgradedCount)),
                    modelName: g.model.name,
                    backdropName: g.backdrop.name,
                    symbolName: g.symbol.name,
                    rarityPermille: 10,
                    centerHex: String(format: "#%06X", g.backdrop.colors.centerColor & 0xFFFFFF),
                    edgeHex: String(format: "#%06X", g.backdrop.colors.edgeColor & 0xFFFFFF),
                    accentHex: String(format: "#%06X", g.backdrop.colors.symbolColor & 0xFFFFFF),
                    textHex: String(format: "#%06X", g.backdrop.colors.textColor & 0xFFFFFF),
                    stickerFileId: Int32(st.sticker.id),
                    stickerRemoteId: st.sticker.remote.id,
                    stickerLocalPath: path,
                    stickerFormat: tg.stickerFormatName(st.format),
                    symbolFileId: Int32(sym.sticker.id),
                    symbolLocalPath: symPath,
                    pinned: rg.isPinned
                ))

            case .sentGiftRegular(let reg):
                if giftFilterTab == 1 { continue }
                let g = reg.gift
                let st = g.sticker
                let path = tg.filePaths[st.sticker.id]
                    ?? (st.sticker.local.isDownloadingCompleted ? st.sticker.local.path : "")
                let center = g.background?.centerColor ?? 0x2B5278
                let edge = g.background?.edgeColor ?? 0x0E1621
                list.append(VisualNftGiftModel(
                    id: "realreg_\(rg.receivedGiftId)",
                    slug: "",
                    title: "Подарок ★\(g.starCount)",
                    symbol: st.emoji.isEmpty ? "🎁" : st.emoji,
                    number: 0,
                    totalSupply: 0,
                    modelName: "Telegram Gift",
                    backdropName: "Original",
                    symbolName: "",
                    rarityPermille: 0,
                    centerHex: String(format: "#%06X", center & 0xFFFFFF),
                    edgeHex: String(format: "#%06X", edge & 0xFFFFFF),
                    accentHex: "#60A5FA",
                    textHex: "#FFFFFF",
                    stickerFileId: Int32(st.sticker.id),
                    stickerRemoteId: st.sticker.remote.id,
                    stickerLocalPath: path,
                    stickerFormat: tg.stickerFormatName(st.format),
                    symbolFileId: 0,
                    symbolLocalPath: "",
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
                    VStack(spacing: 16) {
                        telegramHeroHeader

                        telegramInfoCard

                        giftsShowcaseSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showGiftExplorer = true
                    } label: {
                        Image(systemName: "gift.fill")
                            .foregroundColor(tg.config.accentColor)
                    }
                }
            }
            .sheet(isPresented: $showGiftExplorer) {
                TelegramGiftExplorerSheet(tg: tg)
            }
            .sheet(item: $selectedGift) { gift in
                GiftDetailSheet(
                    gift: gift,
                    accent: tg.config.accentColor,
                    animSpeed: tg.config.animSpeed,
                    canRemove: !gift.id.hasPrefix("real"),
                    onRemove: {
                        var next = tg.config
                        next.visualGifts.removeAll { $0.id == gift.id }
                        withAnimation(tg.config.springAnimation) {
                            tg.saveConfig(next)
                        }
                    }
                )
            }
            .alert("Визуальный номер телефона", isPresented: $showPhoneEditor) {
                TextField("+888 0777 0001", text: $tempPhone)
                Button("Установить визуально") {
                    var next = tg.config
                    next.customPhoneEnabled = true
                    next.customPhone = tempPhone
                    tg.saveConfig(next)
                }
                Button("Вернуть реальный") {
                    var next = tg.config
                    next.customPhoneEnabled = false
                    tg.saveConfig(next)
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Меняется только локально в интерфейсе вашего приложения.")
            }
        }
    }

    private var telegramHeroHeader: some View {
        let avatarPath = tg.me?.profilePhoto.flatMap { tg.filePaths[$0.small.id] }
        let ratio = CGFloat(tg.config.avatarRadiusRatio)
        let heroGift = combinedGifts.first

        return ZStack {
            if let heroGift {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(hex: heroGift.centerHex).opacity(0.65),
                                Color(hex: heroGift.edgeHex).opacity(0.45),
                                Color.white.opacity(0.03)
                            ],
                            center: .top,
                            startRadius: 10,
                            endRadius: 220
                        )
                    )
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            }

            VStack(spacing: 10) {
                ZStack {
                    if let heroGift, !heroGift.symbolLocalPath.isEmpty {
                        // Subtle floating NFT pattern icons around avatar like Telegram profile cover
                        HStack(spacing: 120) {
                            TelegramStickerView(localPath: heroGift.symbolLocalPath, format: "tgs", fallbackEmoji: "", size: 28, speed: tg.config.animSpeed)
                                .opacity(0.45)
                            TelegramStickerView(localPath: heroGift.symbolLocalPath, format: "tgs", fallbackEmoji: "", size: 28, speed: tg.config.animSpeed)
                                .opacity(0.45)
                        }
                    }

                    ChatAvatarView(
                        title: displayName,
                        fileId: tg.me?.profilePhoto?.small.id,
                        filePath: avatarPath,
                        accent: tg.config.accentColor,
                        size: 98,
                        cornerRadius: 98 * ratio
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 98 * ratio, style: .continuous)
                            .stroke(.white.opacity(0.25), lineWidth: 1.5)
                    )
                }

                HStack(spacing: 6) {
                    Text(displayName)
                        .font(.title2.bold())
                        .foregroundColor(.white)

                    if tg.config.localPremiumBadge || (tg.me?.isPremium == true) {
                        Image(systemName: "star.fill")
                            .font(.subheadline)
                            .foregroundColor(tg.config.accentColor)
                    }
                    if tg.config.localVerifiedBadge {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.subheadline)
                            .foregroundColor(.blue)
                    }
                    if !tg.config.customEmojiStatus.isEmpty {
                        Text(tg.config.customEmojiStatus)
                    }
                }

                Text(tg.config.ghostHideOnline ? "был(а) недавно" : "в сети")
                    .font(.subheadline)
                    .foregroundColor(tg.config.ghostHideOnline ? .secondary : tg.config.accentColor)

                HStack(spacing: 12) {
                    Button {
                        tempPhone = tg.config.customPhone
                        showPhoneEditor = true
                    } label: {
                        Label("Номер", systemImage: "phone.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundColor(.white)
                    }

                    Button {
                        showGiftExplorer = true
                    } label: {
                        Label("Добавить NFT", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(tg.config.accentColor.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundColor(tg.config.accentColor)
                    }
                }
                .padding(.top, 4)
            }
            .padding(.vertical, 20)
        }
    }

    private var telegramInfoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                tempPhone = tg.config.customPhone
                showPhoneEditor = true
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(displayedPhone)
                            .font(.body)
                            .foregroundColor(.white)
                        if tg.config.customPhoneEnabled {
                            Text("визуально")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(tg.config.accentColor.opacity(0.22), in: Capsule())
                                .foregroundColor(tg.config.accentColor)
                        }
                    }
                    Text("Мобильный")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }

            Divider().background(Color.white.opacity(0.08)).padding(.leading, 16)

            VStack(alignment: .leading, spacing: 3) {
                Text(usernameText)
                    .font(.body)
                    .foregroundColor(tg.config.accentColor)
                Text("Имя пользователя")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            if !bioText.isEmpty {
                Divider().background(Color.white.opacity(0.08)).padding(.leading, 16)

                VStack(alignment: .leading, spacing: 3) {
                    Text(bioText)
                        .font(.body)
                        .foregroundColor(.white)
                    Text("О себе")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }

    private var giftsShowcaseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("", selection: $giftFilterTab) {
                    Text("Все подарки").tag(0)
                    Text("NFT").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 230)

                Spacer()

                Button {
                    showGiftExplorer = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundColor(tg.config.accentColor)
                }
            }

            if combinedGifts.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "gift")
                        .font(.system(size: 36, weight: .light))
                        .foregroundColor(tg.config.accentColor)
                    Text("Нет подарков на витрине")
                        .font(.subheadline.bold())
                    Text("Нажмите «Добавить NFT», чтобы загрузить настоящие коллекционные NFT-подарки из Telegram (или вставить ссылку t.me/nft/...).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Выбрать NFT из Telegram") {
                        showGiftExplorer = true
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(tg.config.accentColor, in: Capsule())
                    .foregroundColor(.black)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
            } else {
                let cols = [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ]
                LazyVGrid(columns: cols, spacing: 10) {
                    ForEach(combinedGifts) { gift in
                        TelegramNftGiftTile(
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

struct TelegramNftGiftTile: View {
    let gift: VisualNftGiftModel
    let animStyle: String
    let animSpeed: Double

    @State private var phase = false

    var body: some View {
        let dur = max(0.7, 2.2 / max(0.3, animSpeed))

        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [Color(hex: gift.centerHex), Color(hex: gift.edgeHex)],
                        center: phase && animStyle == "holo_orbit" ? .topLeading : .center,
                        startRadius: 6,
                        endRadius: 95
                    )
                )

            VStack(spacing: 4) {
                Spacer(minLength: 4)
                TelegramStickerView(
                    localPath: gift.stickerLocalPath.isEmpty ? nil : gift.stickerLocalPath,
                    format: gift.stickerFormat.isEmpty ? "tgs" : gift.stickerFormat,
                    fallbackEmoji: gift.symbol,
                    size: 72,
                    speed: animSpeed
                )
                .scaleEffect(animStyle == "sparkle_pulse" ? (phase ? 1.07 : 0.96) : 1.0)
                .offset(y: animStyle == "tilt_float" ? (phase ? -3 : 3) : 0)

                Text(gift.title)
                    .font(.caption2.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
            }
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)

            if gift.number > 0 {
                Text("#\(gift.number)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .padding(6)
            }
        }
        .frame(height: 124)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
        )
        .onAppear {
            guard animStyle != "calm" else { return }
            withAnimation(.easeInOut(duration: dur).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
    }
}

private struct TelegramGiftExplorerSheet: View {
    @ObservedObject var tg: TelegramService
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0 // 0 = Live NFT Resale, 1 = Link/Slug, 2 = Regular Gifts
    @State private var slugInput = ""
    @State private var lookupError: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    Text("NFT Telegram").tag(0)
                    Text("По ссылке").tag(1)
                    Text("Обычные").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                if tab == 0 {
                    liveNftMarketTab
                } else if tab == 1 {
                    slugLookupTab
                } else {
                    availableGiftsTab
                }
            }
            .background(tg.config.bgTopColor.ignoresSafeArea())
            .navigationTitle("Подарки Telegram")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                        .foregroundColor(tg.config.accentColor)
                }
            }
            .overlay {
                if isWorking {
                    ZStack {
                        Color.black.opacity(0.55).ignoresSafeArea()
                        ProgressView("Загрузка .tgs модели с серверов Telegram...")
                            .padding(20)
                            .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .task {
                if tg.resaleGifts.isEmpty && tg.availableGifts.isEmpty {
                    await tg.loadLiveNftMarket()
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var liveNftMarketTab: some View {
        Group {
            if tg.isLoadingMarket {
                Spacer()
                ProgressView("Загружаем реальные NFT с Telegram...")
                    .tint(tg.config.accentColor)
                Spacer()
            } else if tg.resaleGifts.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Text(tg.marketError ?? "Коллекционные NFT не загрузились")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Повторить загрузку") {
                        Task { await tg.loadLiveNftMarket() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tg.config.accentColor)
                }
                .padding()
                Spacer()
            } else {
                ScrollView {
                    let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                    LazyVGrid(columns: cols, spacing: 10) {
                        ForEach(tg.resaleGifts, id: \.receivedGiftId) { item in
                            let g = item.gift
                            let st = g.model.sticker
                            let path = tg.filePaths[st.sticker.id]
                                ?? (st.sticker.local.isDownloadingCompleted ? st.sticker.local.path : nil)
                            Button {
                                isWorking = true
                                Task {
                                    await tg.equipUpgradedGift(g)
                                    await MainActor.run {
                                        isWorking = false
                                        dismiss()
                                    }
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack(alignment: .topTrailing) {
                                        RoundedRectangle(cornerRadius: 16)
                                            .fill(
                                                RadialGradient(
                                                    colors: [
                                                        Color(hex: String(format: "#%06X", g.backdrop.colors.centerColor & 0xFFFFFF)),
                                                        Color(hex: String(format: "#%06X", g.backdrop.colors.edgeColor & 0xFFFFFF)),
                                                    ],
                                                    center: .center,
                                                    startRadius: 6,
                                                    endRadius: 95
                                                )
                                            )
                                        TelegramStickerView(
                                            localPath: path,
                                            format: tg.stickerFormatName(st.format),
                                            fallbackEmoji: st.emoji,
                                            size: 82,
                                            speed: tg.config.animSpeed
                                        )
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                                        Text("#\(g.number)")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.black.opacity(0.45), in: Capsule())
                                            .padding(8)
                                    }
                                    .frame(height: 118)

                                    Text(g.title)
                                        .font(.caption.bold())
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Text("\(g.model.name) • \(g.backdrop.name)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(8)
                                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
        }
    }

    private var slugLookupTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Вставьте ссылку t.me/nft/... или имя подарка")
                .font(.headline)
            Text("Например: PlushPepe-1, DurovsCap-7, HeartLocket-42 или https://t.me/nft/PlushPepe-1")
                .font(.caption)
                .foregroundColor(.secondary)

            TextField("https://t.me/nft/PlushPepe-1", text: $slugInput)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(12)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

            if let lookupError {
                Text(lookupError)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            Button {
                isWorking = true
                lookupError = nil
                Task {
                    let err = await tg.lookupAndEquipNft(slugOrUrl: slugInput)
                    await MainActor.run {
                        isWorking = false
                        if let err {
                            lookupError = err
                        } else {
                            dismiss()
                        }
                    }
                }
            } label: {
                Text("Загрузить NFT с Telegram и поставить")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(tg.config.accentColor, in: RoundedRectangle(cornerRadius: 14))
                    .foregroundColor(.black)
            }
            Spacer()
        }
        .padding()
    }

    private var availableGiftsTab: some View {
        ScrollView {
            let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(tg.availableGifts, id: \.gift.id) { ag in
                    let st = ag.gift.sticker
                    let path = tg.filePaths[st.sticker.id]
                        ?? (st.sticker.local.isDownloadingCompleted ? st.sticker.local.path : nil)
                    Button {
                        isWorking = true
                        Task {
                            await tg.equipRegularGift(ag.gift, title: ag.title)
                            await MainActor.run {
                                isWorking = false
                                dismiss()
                            }
                        }
                    } label: {
                        VStack(spacing: 6) {
                            TelegramStickerView(
                                localPath: path,
                                format: tg.stickerFormatName(st.format),
                                fallbackEmoji: st.emoji,
                                size: 68,
                                speed: tg.config.animSpeed
                            )
                            Text(ag.title.isEmpty ? "★\(ag.gift.starCount)" : ag.title)
                                .font(.caption2.bold())
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
        }
    }
}

private struct GiftDetailSheet: View {
    let gift: VisualNftGiftModel
    let accent: Color
    let animSpeed: Double
    let canRemove: Bool
    let onRemove: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [Color(hex: gift.centerHex), Color(hex: gift.edgeHex)],
                                center: .center,
                                startRadius: 12,
                                endRadius: 140
                            )
                        )
                        .frame(height: 220)

                    VStack(spacing: 8) {
                        TelegramStickerView(
                            localPath: gift.stickerLocalPath.isEmpty ? nil : gift.stickerLocalPath,
                            format: gift.stickerFormat.isEmpty ? "tgs" : gift.stickerFormat,
                            fallbackEmoji: gift.symbol,
                            size: 132,
                            speed: animSpeed
                        )
                        Text(gift.title)
                            .font(.title3.bold())
                            .foregroundColor(.white)
                        if gift.number > 0 {
                            Text("Коллекционный подарок #\(gift.number)")
                                .font(.caption)
                                .foregroundColor(.white.opacity(0.8))
                        }
                    }
                }

                VStack(spacing: 10) {
                    if !gift.slug.isEmpty {
                        LabeledContent("Ссылка", value: "t.me/nft/\(gift.slug)")
                    }
                    if gift.totalSupply > 0 {
                        LabeledContent("Выпуск", value: "#\(gift.number) / \(gift.totalSupply)")
                    }
                    LabeledContent("Модель", value: gift.modelName)
                    LabeledContent("Фон", value: gift.backdropName)
                    if !gift.symbolName.isEmpty {
                        LabeledContent("Узор", value: gift.symbolName)
                    }
                }
                .padding()
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

                if canRemove {
                    Button("Убрать с профиля", role: .destructive) {
                        onRemove()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }

                Spacer()
            }
            .padding(20)
            .navigationTitle("Подарок Telegram")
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
