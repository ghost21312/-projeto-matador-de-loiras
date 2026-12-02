import SwiftUI

/// Registrar leitura: livro, páginas e um resumo do que leu. As páginas contam no card de Leitura.
struct ReadingLogSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var habit: Habit
    var date: Date
    @State private var book = ""
    @State private var pages = 10
    @State private var summary = ""
    var log: [ReadingEntry] { (store.db.readings ?? []).sorted { $0.date > $1.date } }
    var books: [String] { var seen = Set<String>(); return log.map(\.book).filter { seen.insert(FoodSearch.normalize($0)).inserted } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Livro").font(.headline).foregroundStyle(ink)
                        TextField("Nome do livro", text: $book).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        if !books.isEmpty {
                            FlowLayout(spacing: 8) { ForEach(books.prefix(6), id: \.self) { b in Chip(title: b, selected: FoodSearch.normalize(b) == FoodSearch.normalize(book)) { book = b } } }
                        }
                    }.panel()
                    VStack(spacing: 10) {
                        Text("Páginas lidas").font(.headline).foregroundStyle(ink).frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 18) {
                            Button { pages = max(1, pages - 1) } label: { Image(systemName: "minus").font(.title3.bold()).frame(width: 50, height: 50).background(Tone.gray.fill, in: Circle()) }
                            Text("\(pages)").font(.system(size: 48, weight: .bold, design: .rounded)).foregroundStyle(ink).contentTransition(.numericText()).frame(minWidth: 90)
                            Button { pages += 1 } label: { Image(systemName: "plus").font(.title3.bold()).frame(width: 50, height: 50).background(mint, in: Circle()) }
                        }.foregroundStyle(ink).animation(.spring(duration: 0.25), value: pages)
                        HStack { ForEach([5, 10, 20, 30], id: \.self) { n in Chip(title: "\(n)", selected: pages == n) { pages = n } } }
                        Text("Meta do dia: \(habit.goal) páginas").font(.caption).foregroundStyle(muted)
                    }.panel()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Resumo do que leu").font(.headline).foregroundStyle(ink)
                        TextField("Ideias principais, o que aprendeu, frases que marcaram…", text: $summary, axis: .vertical).lineLimit(4...12)
                            .padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }.panel()
                    if !log.isEmpty {
                        Text("Seu diário de leitura").font(.headline).foregroundStyle(ink)
                        ForEach(log.prefix(20)) { r in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(r.book).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                                    Spacer()
                                    Text("\(r.pages) pág. · \(r.date.formatted(.dateTime.day().month(.abbreviated)))").font(.caption).foregroundStyle(muted)
                                }
                                if !r.summary.isEmpty { Text(r.summary).font(.caption).foregroundStyle(muted).lineLimit(4) }
                            }.panel()
                        }
                        let total = Dictionary(grouping: log, by: \.book).mapValues { $0.reduce(0) { $0 + $1.pages } }
                        Text(total.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key): \($0.value) páginas" }.joined(separator: " · ")).font(.caption).foregroundStyle(muted)
                    }
                }.padding(20).padding(.bottom, 80)
            }
            .background(paper).scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                Button("Registrar \(pages) páginas") { save() }.buttonStyle(SoftButtonStyle()).disabled(book.trimmingCharacters(in: .whitespaces).isEmpty)
                    .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
            .navigationTitle("Leitura").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
            .onAppear { if book.isEmpty { book = log.first?.book ?? "" }; pages = max(1, habit.goal - store.db.day(date).count(habit)) }
        }
    }
    private func save() {
        let key = Database.key(date, .current)
        let time = Calendar.current.isDateInToday(date) ? Date.now : date
        let entry = ReadingEntry(date: time, book: book.trimmingCharacters(in: .whitespaces), pages: pages, summary: summary.trimmingCharacters(in: .whitespacesAndNewlines))
        store.save { db in
            var day = db.day(date)
            day.entries.append(Entry(habit: habit.id, time: time, quantity: pages, loggedAt: .now))
            db.days[key] = day
            db.readings = (db.readings ?? []) + [entry]
        }
        if store.issue == nil { dismiss() }
    }
}
