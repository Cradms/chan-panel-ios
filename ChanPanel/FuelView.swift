import SwiftUI

struct FuelRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var date: String
    var odo: Double
    var liters: Double
    var price: Double
    var amount: Double
    var full: Bool = true
    var distance: Double? = nil
    var per100: Double? = nil
}

enum FuelStore {
    private static let key = "chanpanel_fuel_records_v1"

    static func load() -> [FuelRecord] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let r = try? JSONDecoder().decode([FuelRecord].self, from: d) else { return [] }
        return recalculated(r)
    }

    static func save(_ records: [FuelRecord]) {
        if let d = try? JSONEncoder().encode(recalculated(records)) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    static func append(_ rec: FuelRecord) {
        var list = load()
        list.append(rec)
        save(list)
    }

    static func remove(_ id: UUID) {
        save(load().filter { $0.id != id })
    }

    static var latestPer100: Double? { load().compactMap { $0.per100 }.last }

    static var avgPer100: Double? {
        let values = load().compactMap { $0.per100 }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// 两次「加满」之间的里程/升数计算这一箱真实油耗；非加满记录不参与区间计算。
    private static func recalculated(_ input: [FuelRecord]) -> [FuelRecord] {
        var list = input.sorted { $0.odo < $1.odo }
        for i in list.indices { list[i].distance = nil; list[i].per100 = nil }
        var lastFull: FuelRecord? = nil
        for i in list.indices where list[i].full {
            if let prev = lastFull {
                let dist = list[i].odo - prev.odo
                if dist > 0 {
                    list[i].distance = dist
                    list[i].per100 = list[i].liters / dist * 100
                }
            }
            lastFull = list[i]
        }
        return list
    }
}

struct FuelView: View {
    @EnvironmentObject var session: AppSession
    @State private var trend = FuelTrend()
    @State private var records: [FuelRecord] = []
    @State private var loading = true
    @State private var showForm = false
    @State private var toast = ""
    @State private var serviceNote = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                overviewCard
                tankCard
                trendCard
                recordsCard
                Text("实测油耗来自本机加油记录（两次加满之间）；仪表估算来自车况 fuelConsumption100km，日趋势来自 car-energy-trend。")
                    .font(.system(size: 11)).foregroundColor(Brand.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(AppBackground())
        .navigationTitle("油耗")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showForm = true } label: {
                    Image(systemName: "plus").font(.system(size: 15, weight: .bold))
                }.accessibilityLabel("添加加油记录")
            }
        }
        .task { await load() }
        .onAppear { records = FuelStore.load() }
        .sheet(isPresented: $showForm) {
            NavigationView {
                FuelFormView { rec in
                    FuelStore.append(rec)
                    records = FuelStore.load()
                    showForm = false
                    toast = "已记录本次加油"
                }
            }
        }
        .overlay(alignment: .bottom) {
            if !toast.isEmpty { ToastView(text: toast).padding(.bottom, 22) }
        }
    }

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("油耗概览").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Image(systemName: "fuelpump.fill").foregroundColor(Brand.accent)
            }
            HStack(spacing: 10) {
                fuelMetric("仪表估算", session.status?.fuelEco ?? "--", "L/100km", Brand.accent)
                fuelMetric("最近实测", FuelStore.latestPer100.map { String(format: "%.1f", $0) } ?? "--", "L/100km", Brand.blue)
                fuelMetric("平均实测", FuelStore.avgPer100.map { String(format: "%.1f", $0) } ?? "--", "L/100km", Brand.green)
            }
            if records.count < 2 {
                Text("添加两次「加满」记录后自动计算真实油耗。")
                    .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
            }
        }
        .card(radius: 18, padding: 14)
    }

    private func fuelMetric(_ title: String, _ value: String, _ unit: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundColor(Brand.tertiary)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundColor(color)
                .lineLimit(1).minimumScaleFactor(0.72)
            Text(unit).font(.system(size: 9.5)).foregroundColor(Brand.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Brand.bg)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var tankCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("当前油量").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Text("\(session.status?.fuel ?? "--") L").font(.system(size: 19, weight: .bold)).foregroundColor(Brand.text)
            }
            if let percent = session.status?.fuelPercent {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Brand.idleBg)
                        Capsule().fill(LinearGradient(colors: [Brand.orange, Brand.green], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(8, geo.size.width * CGFloat(percent) / 100))
                    }
                }.frame(height: 10)
                HStack {
                    Text("\(percent)%\(session.status?.fuelPercentIsEstimated == true ? " · 按 53L 估算" : "")")
                        .font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.secondary)
                    Spacer()
                    Text("续航 \(session.status?.range ?? "--") km").font(.system(size: 12)).foregroundColor(Brand.tertiary)
                }
            } else {
                Text("车况暂无油量百分比，续航 \(session.status?.range ?? "--") km")
                    .font(.system(size: 12)).foregroundColor(Brand.tertiary)
            }
        }
        .card(radius: 18, padding: 14)
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("日油耗趋势").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Text(trend.average.map { String(format: "均值 %.1f L/100km", $0) } ?? "云端未返回")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(Brand.tertiary)
            }
            if loading && trend.points.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 28)
            } else if trend.points.isEmpty {
                EmptyTip(text: serviceNote.isEmpty ? "暂无云端油耗趋势数据" : serviceNote, icon: "chart.bar.xaxis")
            } else {
                barChart(Array(trend.points.suffix(14)))
            }
        }
        .card(radius: 18, padding: 14)
    }

    private func barChart(_ points: [FuelTrendPoint]) -> some View {
        let maxV = max(points.compactMap { $0.value }.max() ?? 0, 1.0)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(points) { p in
                VStack(spacing: 3) {
                    Spacer(minLength: 0)
                    Text(p.value.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 7.5, weight: .medium)).foregroundColor(Brand.tertiary)
                        .lineLimit(1)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(p.value == nil ? Brand.idleBg : Brand.accent.opacity(p.value == maxV ? 1 : 0.62))
                        .frame(height: p.value.map { max(4, 86 * CGFloat($0 / maxV)) } ?? 3)
                    Text(p.label)
                        .font(.system(size: 7)).foregroundColor(Brand.tertiary)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(width: 24)
                }.frame(maxWidth: .infinity)
            }
        }
        .frame(height: 132)
    }

    private var recordsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("加油记录").font(.system(size: 15, weight: .semibold)).foregroundColor(Brand.text)
                Spacer()
                Text("\(records.count) 条").font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
            }
            if records.isEmpty {
                EmptyTip(text: "还没有记录。点右上角 + 添加一次加油，第二次加满后自动算出这一箱油耗。", icon: "fuelpump")
            } else {
                ForEach(Array(records.reversed())) { r in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(r.date).font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.text)
                                if r.full { Text("加满").font(.system(size: 10, weight: .semibold)).foregroundColor(Brand.green).padding(.horizontal, 6).padding(.vertical, 2).background(Brand.okBg).clipShape(Capsule()) }
                            }
                            Text(String(format: "%.0f km · %.2f L · %.2f 元/L", r.odo, r.liters, r.price))
                                .font(.system(size: 11.5)).foregroundColor(Brand.tertiary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(String(format: "¥%.2f", r.amount)).font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.secondary)
                            if let p = r.per100 {
                                Text(String(format: "%.1f L/100km", p)).font(.system(size: 11, weight: .semibold)).foregroundColor(Brand.green)
                            } else if let d = r.distance {
                                Text(String(format: "+%.0f km", d)).font(.system(size: 10.5)).foregroundColor(Brand.tertiary)
                            }
                        }
                    }
                    .padding(10)
                    .background(Brand.bg)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contextMenu {
                        Button(role: .destructive) {
                            FuelStore.remove(r.id)
                            records = FuelStore.load()
                        } label: { Label("删除记录", systemImage: "trash") }
                    }
                }
            }
        }
        .card(radius: 18, padding: 14)
    }

    private func load() async {
        loading = true
        records = FuelStore.load()
        let fetched = await ChanAPI.shared.fetchFuelTrend()
        trend = fetched
        if fetched.points.isEmpty { serviceNote = "当前账号/车型暂无日油耗趋势，或接口暂未返回数据" }
        loading = false
    }
}

struct FuelFormView: View {
    var onSave: (FuelRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date()
    @State private var odo = ""
    @State private var liters = ""
    @State private var price = ""
    @State private var full = true
    @State private var error = ""

    private var amount: Double { (Double(liters) ?? 0) * (Double(price) ?? 0) }

    var body: some View {
        Form {
            Section("本次加油") {
                DatePicker("日期", selection: $date, displayedComponents: .date)
                TextField("总里程（km）", text: $odo).keyboardType(.decimalPad)
                TextField("加油量（L）", text: $liters).keyboardType(.decimalPad)
                TextField("油价（元/L，可留空）", text: $price).keyboardType(.decimalPad)
                Toggle("加满到跳枪", isOn: $full)
                if amount > 0 {
                    HStack { Text("金额"); Spacer(); Text(String(format: "¥%.2f", amount)).foregroundColor(Brand.secondary) }
                }
            }
            Section {
                Button("保存记录") { save() }.frame(maxWidth: .infinity)
                if !error.isEmpty { Text(error).foregroundColor(Brand.orange).font(.system(size: 12)) }
            } footer: {
                Text("真实油耗需要两次加满：本次升数 ÷ 两次加满之间行驶里程 × 100。")
            }
        }
        .navigationTitle("记一笔加油")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        }
    }

    private func save() {
        guard let o = Double(odo.trimmingCharacters(in: .whitespaces)), o > 0,
              let l = Double(liters.trimmingCharacters(in: .whitespaces)), l > 0 else {
            error = "总里程和加油量请填写大于 0 的数字"
            return
        }
        let p = Double(price.trimmingCharacters(in: .whitespaces)) ?? 0
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"
        onSave(FuelRecord(date: df.string(from: date), odo: o, liters: l, price: max(0, p), amount: l * max(0, p), full: full))
    }
}
