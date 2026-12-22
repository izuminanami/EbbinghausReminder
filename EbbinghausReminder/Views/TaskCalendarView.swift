import SwiftUI

struct TaskCalendarView: View {
    @EnvironmentObject private var taskManager: TaskManager
    @EnvironmentObject private var subscriptionStore: SupportSubscriptionStore
    @State private var selectedDate = Date()
    @State private var displayedMonth = Date()
    @State private var isShowingSupport = false
    @State private var formRoute: TaskFormRoute?

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(spacing: 0) {
            header

            // 小さい画面や大きい文字でもタスクに届くよう、カレンダーごとスクロールする
            List {
                Section {
                    monthCalendar
                        .listRowBackground(Color("CardBackground"))
                        .listRowInsets(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14))
                }
                selectedDaySection
            }
            .scrollContentBackground(.hidden)
            .listStyle(.insetGrouped)
            .contentMargins(.top, 0, for: .scrollContent)
        }
        .background(Color("BackgroundColor").ignoresSafeArea())
        .taskUndoToast()
        .sheet(item: $formRoute) { route in
            TaskFormSheet(mode: route.mode, source: "calendar")
        }
        .sheet(isPresented: $isShowingSupport) {
            SupportDeveloperView(source: "calendar")
                .environmentObject(subscriptionStore)
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text("カレンダー")
                .font(.title2.bold())
                .foregroundColor(Color("PrimaryColor"))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            SupportSubscriptionButton(isPresented: $isShowingSupport, source: "calendar")
            Button(action: goToToday) {
                Text("今日")
                    .font(.subheadline.bold())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("今日の日付へ移動")
            Button(action: addTask) {
                Image(systemName: "plus.circle.fill")
                    .headerIcon()
            }
            .accessibilityLabel("タスクを追加")
        }
        .foregroundColor(Color("PrimaryColor"))
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
    }

    private var monthCalendar: some View {
        VStack(spacing: 10) {
            HStack {
                Button { moveMonth(by: -1) } label: {
                    Image(systemName: "chevron.left")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("前の月")
                Spacer()
                Text(displayedMonth, format: .dateTime.year().month(.wide))
                    .font(.headline)
                    .foregroundColor(Color("TextColor"))
                Spacer()
                Button { moveMonth(by: 1) } label: {
                    Image(systemName: "chevron.right")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("次の月")
            }
            .foregroundColor(Color("PrimaryColor"))

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(orderedWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption.bold())
                        .foregroundColor(Color("GrayTextColor"))
                        .frame(maxWidth: .infinity)
                }

                ForEach(Array(monthDays.enumerated()), id: \.offset) { _, date in
                    if let date {
                        calendarDay(date)
                    } else {
                        Color.clear
                            .frame(height: 44)
                    }
                }
            }
        }
        // 7列に収まる範囲で文字サイズの設定に追従する
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func calendarDay(_ date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let hasTasks = taskManager.tasks.contains {
            calendar.isDate($0.scheduledDate, inSameDayAs: date)
        }

        return Button {
            AnalyticsService.shared.log("calendar_date_selected", parameters: [
                "day_bucket": AnalyticsService.dayOffsetBucket(
                    AnalyticsService.dayOffset(from: date)
                ),
                "has_tasks": hasTasks
            ])
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedDate = date
            }
        } label: {
            ZStack(alignment: .bottom) {
                Text("\(calendar.component(.day, from: date))")
                    .font(isToday ? .subheadline.bold() : .subheadline)
                    .foregroundColor(isSelected ? .white : Color(isToday ? "PrimaryColor" : "TextColor"))
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background {
                        Circle()
                            .fill(isSelected ? Color("PrimaryColor") : .clear)
                    }

                if hasTasks {
                    Circle()
                        .fill(isSelected ? Color.white : Color("PrimaryColor"))
                        .frame(width: 5, height: 5)
                        .padding(.bottom, 2)
                }
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(for: date, hasTasks: hasTasks))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var selectedDaySection: some View {
        Section {
            if selectedDayTasks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("この日の復習はありません")
                        .foregroundColor(Color("GrayTextColor"))
                    if selectedDate >= calendar.startOfDay(for: Date()) {
                        Button("この日にタスクを追加", action: addTask)
                            .buttonStyle(.borderless)
                            .foregroundColor(Color("PrimaryColor"))
                            .frame(minHeight: 44)
                    }
                }
                .listRowBackground(Color("CardBackground"))
            } else {
                ForEach(selectedDayTasks) { task in
                    TaskRow(
                        task: task,
                        onEdit: { formRoute = .edit(task) },
                        onComplete: { taskManager.completeTask(task, source: "calendar") },
                        onDelete: { taskManager.deleteTask(task, source: "calendar") }
                    )
                }
            }
        } header: {
            HStack {
                Text(selectedDate, format: .dateTime.month(.wide).day().weekday(.wide))
                    .font(.headline)
                    .foregroundColor(Color("TextColor"))
                Spacer()
                if !selectedDayTasks.isEmpty {
                    Text("\(selectedDayTasks.count)件")
                        .font(.subheadline)
                        .foregroundColor(Color("GrayTextColor"))
                }
            }
            .textCase(nil)
        }
    }

    private var selectedDayTasks: [Task] {
        taskManager.tasks
            .filter { calendar.isDate($0.scheduledDate, inSameDayAs: selectedDate) }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    private var monthDays: [Date?] {
        guard let firstDay = calendar.date(
            from: calendar.dateComponents([.year, .month], from: displayedMonth)
        ), let dayRange = calendar.range(of: .day, in: .month, for: firstDay) else {
            return []
        }

        let weekday = calendar.component(.weekday, from: firstDay)
        let leadingEmptyDays = (weekday - calendar.firstWeekday + 7) % 7
        let emptyDays = Array<Date?>(repeating: nil, count: leadingEmptyDays)
        let dates = dayRange.compactMap { day -> Date? in
            calendar.date(byAdding: .day, value: day - 1, to: firstDay)
        }
        return emptyDays + dates.map(Optional.some)
    }

    private var orderedWeekdaySymbols: [String] {
        let symbols = DateFormatter().veryShortStandaloneWeekdaySymbols ?? ["日", "月", "火", "水", "木", "金", "土"]
        let startIndex = max(calendar.firstWeekday - 1, 0)
        return Array(symbols[startIndex...] + symbols[..<startIndex])
    }

    private func moveMonth(by value: Int) {
        guard let newMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth),
              let firstDay = calendar.date(from: calendar.dateComponents([.year, .month], from: newMonth)) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            displayedMonth = newMonth
            selectedDate = firstDay
        }
        AnalyticsService.shared.log("calendar_month_changed", parameters: [
            "direction": value < 0 ? "previous" : "next"
        ])
    }

    private func goToToday() {
        AnalyticsService.shared.log("calendar_today_tapped")
        withAnimation(.easeInOut(duration: 0.2)) {
            selectedDate = Date()
            displayedMonth = Date()
        }
    }

    private func addTask() {
        AnalyticsService.shared.log("task_add_button_tapped", parameters: ["source": "calendar"])
        formRoute = .add(selectedDate)
    }

    private func accessibilityLabel(for date: Date, hasTasks: Bool) -> String {
        let dateText = date.formatted(.dateTime.year().month().day())
        return hasTasks ? "\(dateText)、復習予定あり" : dateText
    }
}

#Preview {
    TaskCalendarView()
        .environmentObject(TaskManager())
        .environmentObject(SupportSubscriptionStore())
}
