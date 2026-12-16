import SwiftUI
import GampetooCore

/// Port of `WorkoutHeader.tsx`.
///
/// Title (30pt bold, centred) with an optional caption above (`subtitle`, 14pt) and a muted line below
/// (`belowTitle`, 14pt medium white/50). Two optional 40pt round glass-chip buttons: pencil (`onEditWorkout`)
/// and 🤦 (`onForgot`, shown when `showForgotButton`). With `inlineActions` (e.g. `WeeklyScheduleButton`) the
/// buttons share one row with it (it fills the remaining width, on the right under RTL); without it they sit
/// in the leading-top corner (left in RTL), like the web's `absolute end-0 top-0`.
///
/// The 🤦 confirm popup is NOT presented here (a modal must cover the whole tab): put
/// `.forgotYesterdaySheet(isPresented:)`-style `ForgotYesterdaySheet` at the tab root and flip its binding from `onForgot`.
///
/// ```swift
/// WorkoutHeaderView(title: plan.title, belowTitle: plan.resolvedVariantName, showForgotButton: true,
///                   onEditWorkout: { editChoiceOpen = true }, onForgot: { forgotOpen = true }) {
///     WeeklyScheduleButton { scheduleOpen = true }
/// }
/// ```
public struct WorkoutHeaderView<InlineActions: View>: View {
    public let title: String
    public var subtitle: String?
    public var belowTitle: String?
    public var showForgotButton: Bool
    public var onEditWorkout: (() -> Void)?
    public var editLabel: String
    public var onForgot: (() -> Void)?
    private let inlineActions: InlineActions?

    /// - Parameters:
    ///   - title: day / workout title.
    ///   - subtitle: optional caption above the title.
    ///   - belowTitle: plan name under the title (nil/empty hides it).
    ///   - showForgotButton: show 🤦 (calls `onForgot`).
    ///   - onEditWorkout: shows the pencil when non-nil.
    ///   - editLabel: accessibility label of the pencil.
    ///   - onForgot: 🤦 tap.
    ///   - inlineActions: content on the same row as the buttons (the "تقویم هفته" button).
    public init(
        title: String,
        subtitle: String? = nil,
        belowTitle: String? = nil,
        showForgotButton: Bool = false,
        onEditWorkout: (() -> Void)? = nil,
        editLabel: String = "تغییر ترتیب یا حرکت‌های تمرین",
        onForgot: (() -> Void)? = nil,
        @ViewBuilder inlineActions: () -> InlineActions
    ) {
        self.title = title
        self.subtitle = subtitle
        self.belowTitle = belowTitle
        self.showForgotButton = showForgotButton
        self.onEditWorkout = onEditWorkout
        self.editLabel = editLabel
        self.onForgot = onForgot
        self.inlineActions = inlineActions()
    }

    private var hasButtons: Bool { showForgotButton || onEditWorkout != nil }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            if let onEditWorkout {
                Button(action: onEditWorkout) {
                    Image(systemName: "pencil")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .gampetooGlassChip(cornerRadius: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(editLabel)
            }
            if showForgotButton {
                Button { onForgot?() } label: {
                    Text("🤦")
                        .font(.system(size: 20))
                        .frame(width: 40, height: 40)
                        .gampetooGlassChip(cornerRadius: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("فراموشی ثبت اتمام تمرین روز گذشته")
            }
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let inlineActions {
                HStack(spacing: 8) {
                    inlineActions.frame(maxWidth: .infinity)
                    if hasButtons { actionButtons }
                }
                .padding(.bottom, 12)
            }

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(GampetooFont.font(size: 14))
                    .foregroundStyle(.white)
            }

            Text(title)
                .font(GampetooFont.font(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, (subtitle?.isEmpty ?? true) ? 0 : 4)
                .frame(maxWidth: .infinity)

            if let belowTitle, !belowTitle.isEmpty {
                Text(belowTitle)
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            if inlineActions == nil && hasButtons { actionButtons }
        }
        .padding(.bottom, 16)
    }
}

public extension WorkoutHeaderView where InlineActions == EmptyView {
    /// Header without an inline-actions row (buttons float in the top corner).
    init(
        title: String,
        subtitle: String? = nil,
        belowTitle: String? = nil,
        showForgotButton: Bool = false,
        onEditWorkout: (() -> Void)? = nil,
        editLabel: String = "تغییر ترتیب یا حرکت‌های تمرین",
        onForgot: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.belowTitle = belowTitle
        self.showForgotButton = showForgotButton
        self.onEditWorkout = onEditWorkout
        self.editLabel = editLabel
        self.onForgot = onForgot
        self.inlineActions = nil
    }
}

/// The "تقویم هفته" chip that opens `WeeklyScheduleSheet` (the button half of `WeeklyScheduleModal.tsx`):
/// glass-chip, rounded-2xl, py-2.5, 14pt medium, calendar icon 16pt white/60, gap 8.
public struct WeeklyScheduleButton: View {
    public let action: () -> Void
    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.6))
                Text("تقویم هفته")
                    .font(GampetooFont.font(size: 14, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .gampetooGlassChip(cornerRadius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The 🤦 confirmation popup of `WorkoutHeader.tsx` ("یادت رفته دیروز رو ثبت کنی؟"). Full-size overlay: place it
/// at the tab root, e.g. `.overlay { ForgotYesterdaySheet(isPresented: $forgotOpen) }`.
///
/// Confirming shifts the program cycle one day forward and resets today's session
/// (`WorkoutCompletionService.forgetYesterday`), then closes and calls `onConfirmed` (web reloaded the app).
public struct ForgotYesterdaySheet: View {
    @Binding var isPresented: Bool
    var onConfirmed: () -> Void
    @Environment(GampetooStore.self) private var store

    /// - Parameters:
    ///   - isPresented: presentation flag.
    ///   - onConfirmed: called after the cycle was shifted (refresh the page / reset local UI state).
    public init(isPresented: Binding<Bool>, onConfirmed: @escaping () -> Void = {}) {
        self._isPresented = isPresented
        self.onConfirmed = onConfirmed
    }

    public var body: some View {
        Color.clear
            .gampetooModal(isPresented: $isPresented) { card }
            .allowsHitTesting(isPresented)
    }

    private var card: some View {
        VStack(spacing: 0) {
            Text("🤦")
                .font(.system(size: 24))
                .frame(width: 48, height: 48)
                .gampetooGlassChip(cornerRadius: 24)

            Text("یادت رفته دیروز رو ثبت کنی؟")
                .font(GampetooFont.font(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 16)

            Text("اگه دیروز تمرینت رو انجام دادی ولی یادت رفت ثبتش کنی، با این گزینه چرخه‌ی برنامه یک روز جلو می‌ره — یعنی برنامه‌ی امروز، همون برنامه‌ای می‌شه که قرار بود فردا باشه.")
                .font(GampetooFont.font(size: 14))
                .lineSpacing(5.6)
                .foregroundStyle(Color(red: 0xE4 / 255, green: 0xE4 / 255, blue: 0xE7 / 255))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(spacing: 12) {
                TrainingPrimaryButton(title: "فراموشی ثبت تمرین") {
                    WorkoutCompletionService.forgetYesterday(store: store)
                    isPresented = false
                    onConfirmed()
                }
                TrainingGhostButton(title: "متوجه شدم") { isPresented = false }
            }
            .padding(.top, 24)
        }
    }
}
