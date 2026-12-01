import SwiftUI
import GampetooCore

/// Nutrition Plan Library & Editor matching `NutritionPlanLibraryPage` + `NutritionPlanDetailPage`.
public struct NutritionPlanEditorView: View {
    @Environment(GampetooStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var planType: MealPlanType = .workout
    @State private var addingToMealId: String?
    @State private var newFoodName = ""
    @State private var newFoodAmount = ""
    @State private var newFoodCalories = ""
    @State private var freeMealText = ""
    @State private var savedBanner = false

    private var username: String { store.currentUsername ?? "" }

    private var activeProgram: Program {
        _ = store.revision
        return store.programEngine.getActiveProgram(username: username)
    }

    private var currentPlan: MealPlan {
        planType == .workout ? activeProgram.nutrition.workout : activeProgram.nutrition.rest
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("نوع روز", selection: $planType) {
                        Text("روز تمرین").tag(MealPlanType.workout)
                        Text("روز استراحت").tag(MealPlanType.rest)
                    }
                    .pickerStyle(.segmented)

                    ForEach(Array(currentPlan.meals.enumerated()), id: \.element.id) { mealIdx, section in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(section.icon)
                                Text(section.title)
                                    .font(GampetooFont.font(size: 15.5, weight: .bold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { section.enabled ?? true },
                                    set: { newVal in
                                        mutateCurrentPlan { plan in
                                            plan.meals[mealIdx].enabled = newVal
                                        }
                                    }
                                ))
                                .labelsHidden()
                                .tint(GampetooColors.avocadoLime)
                            }

                            if section.enabled ?? true {
                                ForEach(section.foods) { food in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(food.name)
                                                .font(GampetooFont.font(size: 14, weight: .semibold))
                                                .foregroundStyle(.white)
                                            Text(food.amount)
                                                .font(GampetooFont.font(size: 12))
                                                .foregroundStyle(Color.white.opacity(0.65))
                                        }
                                        Spacer()
                                        if let cal = food.calories {
                                            Text("\(DateUtility.toPersianDigits("\(Int(cal.rounded()))")) kcal")
                                                .font(GampetooFont.font(size: 12.5, weight: .semibold))
                                                .foregroundStyle(GampetooColors.avocadoYellow)
                                        }
                                        Button {
                                            GampetooHaptics.light()
                                            mutateCurrentPlan { plan in
                                                plan.meals[mealIdx].foods.removeAll { $0.id == food.id }
                                            }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 12))
                                                .foregroundStyle(GampetooColors.proteinUnder)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(10)
                                    .gampetooGlassChip(cornerRadius: 12)
                                }

                                if addingToMealId == section.id {
                                    VStack(spacing: 8) {
                                        TextField("نام غذا", text: $newFoodName)
                                            .padding(10)
                                            .gampetooGlassChip(cornerRadius: 12)
                                        HStack(spacing: 8) {
                                            TextField("مقدار (مثلاً ۱۵۰ گرم)", text: $newFoodAmount)
                                                .padding(10)
                                                .gampetooGlassChip(cornerRadius: 12)
                                            TextField("کالری", text: $newFoodCalories)
                                                .keyboardType(.decimalPad)
                                                .padding(10)
                                                .frame(width: 90)
                                                .gampetooGlassChip(cornerRadius: 12)
                                        }
                                        HStack(spacing: 8) {
                                            Button("لغو") {
                                                addingToMealId = nil
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .gampetooGlassChip(cornerRadius: 12)

                                            Button("افزودن") {
                                                let name = newFoodName.trimmingCharacters(in: .whitespaces)
                                                guard !name.isEmpty else { return }
                                                mutateCurrentPlan { plan in
                                                    plan.meals[mealIdx].foods.append(PlanFoodItem(
                                                        id: UUID().uuidString.lowercased(),
                                                        name: name,
                                                        amount: newFoodAmount.isEmpty ? "۱ سهم" : newFoodAmount,
                                                        calories: Double(newFoodCalories)
                                                    ))
                                                }
                                                newFoodName = ""
                                                newFoodAmount = ""
                                                newFoodCalories = ""
                                                addingToMealId = nil
                                                GampetooHaptics.success()
                                            }
                                            .foregroundStyle(GampetooColors.avocadoYellow)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .gampetooGlassAction(cornerRadius: 12)
                                        }
                                    }
                                    .foregroundStyle(.white)
                                } else {
                                    Button {
                                        addingToMealId = section.id
                                    } label: {
                                        Label("افزودن غذا به \(section.title)", systemImage: "plus.circle")
                                            .font(GampetooFont.font(size: 13, weight: .semibold))
                                            .foregroundStyle(GampetooColors.avocadoYellow)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                            .gampetooGlassChip(cornerRadius: 12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(16)
                        .gampetooGlassPanel(cornerRadius: 22)
                    }

                    // Free Meal Editor
                    VStack(alignment: .leading, spacing: 10) {
                        Label("وعده آزاد", systemImage: "sparkles")
                            .font(GampetooFont.font(size: 15, weight: .bold))
                            .foregroundStyle(GampetooColors.avocadoYellow)

                        TextField("توضیحات وعده آزاد...", text: $freeMealText, axis: .vertical)
                            .lineLimit(2...4)
                            .foregroundStyle(.white)
                            .padding(12)
                            .gampetooGlassChip(cornerRadius: 14)

                        Button {
                            mutateCurrentPlan { plan in
                                plan.freeMeal = freeMealText
                            }
                            GampetooHaptics.success()
                            withAnimation { savedBanner = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                withAnimation { savedBanner = false }
                            }
                        } label: {
                            Text(savedBanner ? "ذخیره شد ✅" : "ذخیره وعده آزاد")
                                .font(GampetooFont.font(size: 14, weight: .bold))
                                .foregroundStyle(GampetooColors.avocadoYellow)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .gampetooGlassAction(cornerRadius: 14)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .gampetooGlassPanel(cornerRadius: 22)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .background(GampetooMeshBackground())
            .navigationTitle("برنامه غذایی")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("بستن") { dismiss() }
                        .foregroundStyle(GampetooColors.avocadoYellow)
                }
            }
        }
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear {
            freeMealText = currentPlan.freeMeal
        }
        .onChange(of: planType) { _, _ in
            freeMealText = currentPlan.freeMeal
        }
    }

    private func mutateCurrentPlan(_ edit: (inout MealPlan) -> Void) {
        var program = store.programEngine.getActiveProgram(username: username)
        if planType == .workout {
            edit(&program.nutrition.workout)
        } else {
            edit(&program.nutrition.rest)
        }
        store.programEngine.updateProgram(program, username: username, trackAsUserEdit: true)
    }
}
