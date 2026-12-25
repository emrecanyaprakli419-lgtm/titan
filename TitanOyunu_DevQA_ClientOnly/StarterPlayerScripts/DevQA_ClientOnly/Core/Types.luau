--!strict
--[[
	DevQA_ClientOnly/Core/Types.luau
	%100 Client-Side tip tanımları.
]]

export type LogLevel = "INFO" | "WARN" | "ERROR" | "EVENT" | "QA"

export type LogEntry = {
	id: number,
	timestamp: number,
	timeText: string,
	level: LogLevel,
	category: string,
	message: string,
}

export type QAResult = {
	scenarioId: string,
	passed: boolean,
	durationMs: number,
	summary: string,
	details: { string },
	timestamp: number,
}

export type TitanClass = "Normal" | "Shifter" | "Boss" | "Crawling" | "Limbless" | "Dead"

export type TitanSnapshot = {
	name: string,
	model: Model,
	titanClass: TitanClass,
	distance: number,
	position: Vector3,
	napeHP: number,
	napeMax: number,
	napeGuard: boolean,
	dead: boolean,
	action: string,
	attackType: string,
	attackWindup: boolean,
	attackRecover: boolean,
	charging: boolean,
	crawling: boolean,
	staggered: boolean,
	limbless: boolean,
	steaming: boolean,
	targetUserId: number,
	targetName: string,
	scale: number,
	shifterType: string,
	safeZoneMargin: number,
	inSafeZone: boolean,
	hasNapePart: boolean,
}

export type CombatEvent = {
	timestamp: number,
	kind: string,
	actor: string,
	detail: string,
	value: number?,
}

export type RemoteInventoryItem = {
	name: string,
	className: string,
	path: string,
	isKnown: boolean,
}

export type VisualLayers = {
	TitanHighlights: boolean,
	PlayerHighlights: boolean,
	InfoBillboards: boolean,
	NapeHitboxes: boolean,
	BodyHitboxes: boolean,
	AttackRanges: boolean,
	DetectRanges: boolean,
	SafeZoneBoundary: boolean,
	TargetLines: boolean,
}

return {}
