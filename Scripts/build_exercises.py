"""Gera App/Exercises.json a partir do free-exercise-db (domínio público, Unlicense).
Uso: python3 Scripts/build_exercises.py caminho/para/exercises.json
Fonte: https://github.com/yuhonas/free-exercise-db
"""
import json, sys
PT = {
 "Barbell_Bench_Press_-_Medium_Grip":"Supino reto com barra","Dumbbell_Bench_Press":"Supino reto com halteres",
 "Barbell_Incline_Bench_Press_-_Medium_Grip":"Supino inclinado com barra","Incline_Dumbbell_Press":"Supino inclinado com halteres",
 "Decline_Barbell_Bench_Press":"Supino declinado com barra","Close-Grip_Barbell_Bench_Press":"Supino fechado",
 "Machine_Bench_Press":"Supino na máquina","Dumbbell_Flyes":"Crucifixo com halteres","Incline_Dumbbell_Flyes":"Crucifixo inclinado",
 "Butterfly":"Voador (peck deck)","Cable_Crossover":"Crossover na polia","Low_Cable_Crossover":"Crossover polia baixa",
 "Pushups":"Flexão de braço","Push-Up_Wide":"Flexão aberta","Decline_Push-Up":"Flexão declinada","Incline_Push-Up":"Flexão inclinada",
 "Dips_-_Chest_Version":"Paralelas (peito)","Dips_-_Triceps_Version":"Paralelas (tríceps)","Bench_Dips":"Mergulho no banco",
 "Pullups":"Barra fixa","Chin-Up":"Barra fixa supinada","Band_Assisted_Pull-Up":"Barra fixa com elástico",
 "Wide-Grip_Lat_Pulldown":"Puxada frontal aberta","Close-Grip_Front_Lat_Pulldown":"Puxada frontal fechada","One_Arm_Lat_Pulldown":"Puxada unilateral",
 "Bent_Over_Barbell_Row":"Remada curvada com barra","One-Arm_Dumbbell_Row":"Remada unilateral com halter","Seated_Cable_Rows":"Remada baixa na polia",
 "T-Bar_Row_with_Handle":"Remada cavalinho","Bent_Over_Two-Dumbbell_Row":"Remada curvada com halteres","Inverted_Row":"Remada invertida",
 "Straight-Arm_Pulldown":"Pulldown braços estendidos","Barbell_Deadlift":"Levantamento terra","Romanian_Deadlift":"Levantamento terra romeno",
 "Stiff-Legged_Barbell_Deadlift":"Stiff com barra","Stiff-Legged_Dumbbell_Deadlift":"Stiff com halteres","Sumo_Deadlift":"Terra sumô",
 "Hyperextensions_Back_Extensions":"Hiperextensão lombar","Good_Morning":"Bom dia (good morning)",
 "Barbell_Squat":"Agachamento livre","Barbell_Full_Squat":"Agachamento completo","Front_Barbell_Squat":"Agachamento frontal",
 "Bodyweight_Squat":"Agachamento livre (peso corporal)","Goblet_Squat":"Agachamento goblet","Dumbbell_Squat":"Agachamento com halteres",
 "Hack_Squat":"Hack squat","Smith_Machine_Squat":"Agachamento no Smith","Leg_Press":"Leg press","Narrow_Stance_Leg_Press":"Leg press pés fechados",
 "Barbell_Lunge":"Afundo com barra","Dumbbell_Lunges":"Afundo com halteres","Bodyweight_Walking_Lunge":"Passada",
 "Barbell_Walking_Lunge":"Passada com barra","Split_Squat_with_Dumbbells":"Agachamento búlgaro","Dumbbell_Step_Ups":"Subida no banco",
 "Leg_Extensions":"Cadeira extensora","Lying_Leg_Curls":"Mesa flexora","Seated_Leg_Curl":"Cadeira flexora","Standing_Leg_Curl":"Flexora em pé",
 "Barbell_Hip_Thrust":"Elevação pélvica","Barbell_Glute_Bridge":"Ponte de glúteo com barra","Single_Leg_Glute_Bridge":"Ponte de glúteo unilateral",
 "Glute_Kickback":"Glúteo coice","Thigh_Abductor":"Cadeira abdutora","Thigh_Adductor":"Cadeira adutora",
 "Standing_Calf_Raises":"Panturrilha em pé","Seated_Calf_Raise":"Panturrilha sentado","Calf_Press_On_The_Leg_Press_Machine":"Panturrilha no leg press",
 "Donkey_Calf_Raises":"Panturrilha burrinho","Barbell_Shoulder_Press":"Desenvolvimento com barra","Dumbbell_Shoulder_Press":"Desenvolvimento com halteres",
 "Standing_Military_Press":"Desenvolvimento militar em pé","Seated_Barbell_Military_Press":"Desenvolvimento militar sentado",
 "Machine_Shoulder_Military_Press":"Desenvolvimento na máquina","Arnold_Dumbbell_Press":"Desenvolvimento Arnold","Side_Lateral_Raise":"Elevação lateral",
 "Cable_Seated_Lateral_Raise":"Elevação lateral na polia","Front_Dumbbell_Raise":"Elevação frontal","Front_Plate_Raise":"Elevação frontal com anilha",
 "Seated_Bent-Over_Rear_Delt_Raise":"Crucifixo invertido sentado","Cable_Rear_Delt_Fly":"Crucifixo invertido na polia","Reverse_Flyes":"Crucifixo invertido",
 "Face_Pull":"Face pull","Upright_Barbell_Row":"Remada alta","Barbell_Shrug":"Encolhimento com barra","Dumbbell_Shrug":"Encolhimento com halteres",
 "Barbell_Curl":"Rosca direta","EZ-Bar_Curl":"Rosca direta barra W","Dumbbell_Bicep_Curl":"Rosca com halteres","Alternate_Hammer_Curl":"Rosca martelo alternada",
 "Hammer_Curls":"Rosca martelo","Preacher_Curl":"Rosca Scott","Concentration_Curls":"Rosca concentrada","Alternate_Incline_Dumbbell_Curl":"Rosca inclinada alternada",
 "Cable_Hammer_Curls_-_Rope_Attachment":"Rosca martelo na corda","Standing_Biceps_Cable_Curl":"Rosca na polia","Machine_Bicep_Curl":"Rosca na máquina",
 "Triceps_Pushdown":"Tríceps pulley","Triceps_Pushdown_-_Rope_Attachment":"Tríceps corda","Triceps_Pushdown_-_V-Bar_Attachment":"Tríceps barra V",
 "Reverse_Grip_Triceps_Pushdown":"Tríceps pulley inverso","EZ-Bar_Skullcrusher":"Tríceps testa","Cable_Rope_Overhead_Triceps_Extension":"Tríceps francês na corda",
 "Standing_Dumbbell_Triceps_Extension":"Tríceps francês com halter","Tricep_Dumbbell_Kickback":"Tríceps coice","Machine_Triceps_Extension":"Tríceps na máquina",
 "Palms-Down_Wrist_Curl_Over_A_Bench":"Rosca de punho","Plank":"Prancha","Crunches":"Abdominal crunch","Cable_Crunch":"Abdominal na polia",
 "Ab_Crunch_Machine":"Abdominal na máquina","Hanging_Leg_Raise":"Elevação de pernas na barra","Flat_Bench_Lying_Leg_Raise":"Elevação de pernas no banco",
 "Russian_Twist":"Giro russo","Ab_Roller":"Roda abdominal","Mountain_Climbers":"Escalador","Air_Bike":"Abdominal bicicleta","Decline_Crunch":"Abdominal declinado",
 "Running_Treadmill":"Corrida na esteira","Walking_Treadmill":"Caminhada na esteira","Jogging_Treadmill":"Trote na esteira","Bicycling_Stationary":"Bicicleta ergométrica",
 "Rowing_Stationary":"Remo ergômetro","Elliptical_Trainer":"Elíptico","Step_Mill":"Escada (step mill)","One-Arm_Kettlebell_Swings":"Swing com kettlebell",
 "Power_Clean":"Power clean","Clean_and_Jerk":"Arremesso (clean and jerk)","Snatch":"Arranco (snatch)","Smith_Machine_Bench_Press":"Supino no Smith",
 "Leverage_Chest_Press":"Supino articulado","Incline_Push-Up_Medium":"Flexão inclinada","V-Bar_Pulldown":"Puxada triângulo","Cable_Deadlifts":"Terra na polia",
}
def main(path):
    data = json.load(open(path))
    ids = {e["id"] for e in data}
    missing = [k for k in PT if k not in ids]
    out = []
    for e in sorted(data, key=lambda e: (e["id"] not in PT, e["name"])):
        out.append({"id": e["id"], "n": e["name"], **({"pt": PT[e["id"]]} if e["id"] in PT else {}),
                    "p": e["primaryMuscles"], "s": e["secondaryMuscles"], "e": e.get("equipment") or "other",
                    "c": e["category"], "i": len(e.get("images", []))})
    json.dump(out, open("App/Exercises.json", "w"), ensure_ascii=False, separators=(",", ":"))
    print(len(out), "exercícios;", len(PT) - len(missing), "com nome em PT; sem correspondência:", missing)
main(sys.argv[1])
