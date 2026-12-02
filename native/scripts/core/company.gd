class_name Company
extends RefCounted
## The player's company: one bank account and one loan for every city it runs lines in.

var money: float = Defs.CFG["startMoney"]
var loan: float = 0.0
var name := "Körfez Ulaşım"


func borrow() -> bool:
	var a: float = minf(Defs.CFG["loanStep"], Defs.CFG["maxLoan"] - loan)
	if a <= 0: return false
	loan += a; money += a
	return true


func repay() -> bool:
	var a: float = minf(Defs.CFG["loanStep"], loan)
	if a <= 0 or money < a: return false
	loan -= a; money -= a
	return true


func serialize() -> Dictionary:
	return {"money": roundf(money), "loan": loan, "name": name}


func restore(d: Dictionary) -> void:
	money = float(d.get("money", money)); loan = float(d.get("loan", 0)); name = str(d.get("name", name))
