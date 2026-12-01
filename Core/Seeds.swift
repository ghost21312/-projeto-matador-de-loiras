import Foundation
enum Seeds {
    static let habits: [Habit] = [
        Habit(name:"Acordar",symbol:"sunrise.fill",unit:"registro",goal:1,area:3),
        Habit(name:"Higiene",symbol:"shower.fill",unit:"registro",goal:1,area:1),
        Habit(name:"Água",symbol:"drop.fill",unit:"copos",goal:4,area:1,enabled:false),
        Habit(name:"Café",symbol:"cup.and.saucer.fill",unit:"porções",goal:4,area:1,limit:true),
        Habit(name:"Alimentação",symbol:"fork.knife",unit:"refeições planejadas",goal:2,area:1),
        Habit(name:"Sono",symbol:"moon.stars.fill",unit:"registro",goal:1,area:1),
        Habit(name:"Academia",symbol:"dumbbell.fill",unit:"treino",goal:1,area:1,weekdays:[2,4,6]),
        Habit(name:"Leitura",symbol:"book.fill",unit:"páginas",goal:5,area:2),
        Habit(name:"Comunicação",symbol:"waveform",unit:"min",goal:5,area:4),
        Habit(name:"Trabalho",symbol:"briefcase.fill",unit:"blocos de 1 h",goal:2,area:2,weekdays:Array(2...6)),
        Habit(name:"Interação social",symbol:"person.2.fill",unit:"interação",goal:1,area:4)
    ] + ["Higiene bucal","Cuidados com a pele","Protetor solar","Arrumar o cabelo","Hidratação da pele","Higiene pessoal","Aparar bigode e cavanhaque","Cortar as unhas","Organizar roupas","Cuidar dos calçados"].enumerated().map { Habit(name:$1,symbol:"sparkles",unit:"vez",goal:1,area:1,weekdays:$0 < 6 ? Array(1...7) : [7],enabled:false) }
    static let slots: [Slot] = {
        let weekdays = Array(2...6)
        let rows: [(Int,String,Int)] = [(490,"Água e cama",10),(500,"Banho e higiene",20),(520,"Café da manhã e planejamento",20),(540,"Trabalho",60),(630,"Intervalo",15),(645,"Prospecção e follow-ups",60),(720,"Almoço",45),(780,"Tempo pessoal",50),(840,"Estudo",40),(900,"Atividade física",60),(990,"Banho e lanche",30),(1020,"Leitura",15),(1035,"Comunicação",10),(1065,"Atividade externa",60),(1170,"Jantar",30),(1200,"Lazer",120),(1390,"Higiene e revisão",20),(1420,"Dormir",10)]
        return rows.map { Slot(title:$0.1,start:$0.0,duration:$0.2,days:weekdays) } + [Slot(title:"Atividade externa",start:600,duration:60,days:[7]),Slot(title:"Amigos e lazer",start:960,duration:90,days:[7]),Slot(title:"Almoço em família",start:750,duration:90,days:[1]),Slot(title:"Descanso",start:900,duration:90,days:[1])]
    }()
}
