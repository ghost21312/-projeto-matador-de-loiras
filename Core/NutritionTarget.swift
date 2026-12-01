import Foundation
struct NutritionTarget {
    static func estimate(age:Int,height:Double,weight:Double,coefficient:Int,activity:Double)->Int?{
        guard (19...100).contains(age),(90...250).contains(height),(25...350).contains(weight),[-161,5].contains(coefficient),[1.2,1.55,1.725].contains(activity) else{return nil}
        let basal=10*weight+6.25*height-5*Double(age)+Double(coefficient)
        return Int((basal*activity).rounded())
    }
}
