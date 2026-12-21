local BRPlayerCharacterBase = {
  ServerRPC = {},
  ClientRPC = {},
  MulticastRPC = {},
  LuaEventContainer = {}
}
BRPlayerCharacterBase.ServerRPC.ServerRPC_NearDeathGiveupRescue = {
  Reliable = true,
  Params = {}
}
BRPlayerCharacterBase.ServerRPC.ServerRPC_CarryDeadBox = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Object
  }
}
BRPlayerCharacterBase.ServerRPC.RPC_Server_GmPlayAction = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Int
  }
}
BRPlayerCharacterBase.MulticastRPC.MulticastRPC_GmPlayAction = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Int
  }
}
BRPlayerCharacterBase.ClientRPC.RPC_Client_SetShouldCheckPassWall = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Bool
  }
}
local ENetRole = import("ENetRole")
local EPawnState = import("EPawnState")
local ESpecialMovementType = import("ESpecialMovementType")
local ESpiderSwingMoveState = import("ESpiderSwingMoveState")
local ESurviveWeaponPropSlot = import("ESurviveWeaponPropSlot")
local EParachuteState = import("EParachuteState")
local EMovementMode = import("EMovementMode")
local EStateType = import("EStateType")
local ESTEPoseState = import("ESTEPoseState")
local EGameModeType = import("EGameModeType")
local STExtraGameStateBase = import("STExtraGameStateBase")
local UKismetSystemLibrary = import("KismetSystemLibrary")
local USTExtraBlueprintFunctionLibrary = import("STExtraBlueprintFunctionLibrary")
local GameplayData = require("GameLua.GameCore.Data.GameplayData")
local GamePlayTools = require("GameLua.Mod.BaseMod.Common.GamePlayTools")
local MatchModeIds = require("GameLua.Mod.BaseMod.GamePlay.Config.MatchModeIdsConfig")
local SKILL_SUB_ANIM_INSTANCE_FALLBACK = {
  [1000214] = 1030214
}

function BRPlayerCharacterBase:_PostConstruct()
  BRPlayerCharacterBase.__super._PostConstruct(self)
  self:InitAddSpecialMoveInfo()
  self.bCanNearDeathGiveup = true
  print(bWriteLog and "BRPlayerCharacterBase:_PostConstruct bCanNearDeathGiveup true")
  if Client and self.ReplicatedMovement then
    print(bWriteLog and "BRPlayerCharacterBase:_PostConstruct enforce replicate movement")
    self.ReplicatedMovement.Location = self:K2_GetActorLocation()
    self.ReplicatedMovement.Rotation = self:K2_GetActorRotation()
  end
end

function BRPlayerCharacterBase:EnsureSkillSubAnimInstances()
  local uAnimParamsComp = self:GetAnimParamsComponent()
  if not slua.isValid(uAnimParamsComp) then
    return
  end
  local uSkillSubAnimInstances = uAnimParamsComp.SkillSubAnimInstances
  if not uSkillSubAnimInstances then
    print(bWriteLog and "BRPlayerCharacterBase:EnsureSkillSubAnimInstances SkillSubAnimInstances not accessible")
    return
  end
  for nSkillID, nSourceSkillID in pairs(SKILL_SUB_ANIM_INSTANCE_FALLBACK) do
    local _, bExist = uSkillSubAnimInstances:Get(nSkillID)
    if not bExist then
      local uSourceAnimClass = uSkillSubAnimInstances:Get(nSourceSkillID)
      if uSourceAnimClass then
        uSkillSubAnimInstances:Add(nSkillID, uSourceAnimClass)
        print(bWriteLog and string.format("BRPlayerCharacterBase:EnsureSkillSubAnimInstances add SkillID:%d from:%d", nSkillID, nSourceSkillID))
      end
    end
  end
end

function BRPlayerCharacterBase:ReceiveBeginPlay()
  BRPlayerCharacterBase.__super.ReceiveBeginPlay(self)
  self:AddControlEvent(self, "MovementModeChangedDelegate", self.HandleOnMovementModeChangedNew, self)
  if self:HasAuthority() and self:CheckAddCheckFallingDistanceComponent() then
    local CheckFallingDistanceComponent_C = import("CheckFallingDistanceComponent")
    if slua.isValid(CheckFallingDistanceComponent_C) and not slua.isValid(self:GetComponentByClass(CheckFallingDistanceComponent_C)) then
      print(bWriteLog and "BRPlayerCharacterBase:ReceiveBeginPlay Add CheckFallingDistanceComponent")
      Game:AddComponent(CheckFallingDistanceComponent_C, self, "CheckFallingDistanceComponent")
    end
  end
  if slua.isValid(self.STCharacterMovement) then
    self.STCharacterMovement.bPositiveBlowUp = true
  end
  if self.Role == ENetRole.ROLE_AutonomousProxy then
    self:AddControlEvent(self, "OnPawnStateDisabled", self.OnPawnStateChange, self)
    self:AddControlEvent(self, "OnPawnStateEnabled", self.OnPawnStateChange, self)
    self:AddControlEventConditionOnly(self, "OnAttrChangeEventDelegate", {
      AttrName = {
        "bCanSelfRescue"
      }
    }, self.CharacterAttrChangeEvent, self)
  end
  if Client then
    printf(bWriteLog and "BRPlayerCharacterBase:ReceiveBeginPlay, PlayerKey:%u ", self.PlayerKey)
    GameplayData.AddCharacter(self.Object)
    self:EnsureSkillSubAnimInstances()
  else
    self:AddCommonEventWithConditions(EVENTTYPE_INGAME_NORMAL, EVENTID_GAME_MODE_STATE_CHANGE, {
      [1] = "FinishedState"
    }, self.HandleFinishedState, self)
  end
end

function BRPlayerCharacterBase:CharacterAttrChangeEvent(uPawn, AttrName, AttrVal)
  BRPlayerCharacterBase.__super.CharacterAttrChangeEvent(self, uPawn, AttrName, AttrVal)
  if self.Object ~= uPawn then
    return
  end
  if self.Role == ENetRole.ROLE_AutonomousProxy and AttrName == "bCanSelfRescue" then
    local uPlayerController = self:GetPlayerControllerSafety()
    if slua.isValid(uPlayerController) then
      uPlayerController:BroadcastUIMessage("UIMsg_CanSelfRescue", 0, "", "")
    end
  end
end

function BRPlayerCharacterBase:OnPawnStateChange(PawnState)
  print("BRPlayerCharacterBase:OnPawnStateChange:", PawnState)
  if PawnState == EPawnState.SwitchPP then
    local uPlayerController = self:GetPlayerControllerSafety()
    if slua.isValid(uPlayerController) then
      uPlayerController:BroadcastUIMessage("UIMsg_FPPModeChange", 0, "", "")
    end
  end
end

function BRPlayerCharacterBase:HandleFinishedState()
  print(bWriteLog and "BRPlayerCharacterBase:HandleFinishedState", self.STCharacterMovement)
  if slua.isValid(self.STCharacterMovement) and self.STCharacterMovement.SetDynamicSimpleQueryConfigDisable then
    local EDynamicSimpleQueryConfigDisableMask = import("EDynamicSimpleQueryConfigDisableMask")
    self.STCharacterMovement:SetDynamicSimpleQueryConfigDisable(EDynamicSimpleQueryConfigDisableMask.Bit0, true)
  end
end

function BRPlayerCharacterBase:CheckAddCheckFallingDistanceComponent()
  if CGameMode and CGameMode.GameModeType and CGameState and CGameState.GameModeID then
    local GameModeType = CGameMode.GameModeType
    local GameModeID = tonumber(CGameState.GameModeID)
    local bModeTypeSatisfy = GameModeType == EGameModeType.ETypicalGameMode or GameModeType == EGameModeType.EFourInOneGameMode or GameModeType == EGameModeType.EHeavyWeaponGameMode
    local bModeIDSatisfy = not MatchModeIds[GameModeID]
    print(bWriteLog and bWriteLog and "BRPlayerCharacterBase:CheckAddCheckFallingDistanceComponent:", GameModeType, GameModeID, bModeTypeSatisfy, bModeIDSatisfy)
    return bModeTypeSatisfy and bModeIDSatisfy
  end
  return false
end

function BRPlayerCharacterBase:LuaHandleParachuteStateChanged(LastParachuteState, NewParachuteState)
  BRPlayerCharacterBase.__super.LuaHandleParachuteStateChanged(self, LastParachuteState, NewParachuteState)
  if not Client then
    local uCurrentPlayerControl = self:GetPlayerControllerSafety()
    if slua.isValid(uCurrentPlayerControl) and uCurrentPlayerControl.CheckParachuteOpenFeature then
      if NewParachuteState == EParachuteState.PS_Opening then
        if uCurrentPlayerControl.CheckParachuteOpenFeature.SatrtCheckShowParachuteCloseUI then
          uCurrentPlayerControl.CheckParachuteOpenFeature:SatrtCheckShowParachuteCloseUI()
        end
      elseif NewParachuteState == EParachuteState.PS_None then
        if uCurrentPlayerControl.CheckParachuteOpenFeature.RecoverParachuteOpenParam then
          uCurrentPlayerControl.CheckParachuteOpenFeature:RecoverParachuteOpenParam()
        end
        if uCurrentPlayerControl.CheckParachuteOpenFeature.ClearTimerAndState then
          uCurrentPlayerControl.CheckParachuteOpenFeature:ClearTimerAndState()
        end
      end
    end
  end
end

function BRPlayerCharacterBase:OnLanded()
  printf("BRPlayerCharacterBase:OnLanded PlayerKey:%d", self.PlayerKey)
  if self.HandleOnLanded then
    self:HandleOnLanded(-1)
  end
  if not Client then
    local uCurrentPlayerControl = self:GetPlayerControllerSafety()
    if slua.isValid(uCurrentPlayerControl) and uCurrentPlayerControl.CheckParachuteOpenFeature then
      if uCurrentPlayerControl.CheckParachuteOpenFeature.ClearTimerAndState then
        uCurrentPlayerControl.CheckParachuteOpenFeature:ClearTimerAndState()
      end
      if uCurrentPlayerControl.CheckParachuteOpenFeature.ResetCheckShowUI then
        uCurrentPlayerControl.CheckParachuteOpenFeature:ResetCheckShowUI()
      end
    end
  end
  if Game:IsValid(self.DivingComponent) and self.DivingComponent.DivingComponentHandleOnLanded then
    self.DivingComponent:DivingComponentHandleOnLanded()
  end
end

function BRPlayerCharacterBase:CheckCanRecipientDelivery()
  if not slua.isValid(self.DivingComponent) then
    print(bWriteLog and "BRPlayerCharacterBase CheckCanRecipientDelivery, DivingComponent is invalid.")
    return true
  end
  if self.DivingComponent.GetVolumeRegionType then
    local nVolumeRegionType = self.DivingComponent:GetVolumeRegionType()
    print(bWriteLog and "BRPlayerCharacterBase CheckCanRecipientDelivery, nVolumeRegionType=" .. tostring(nVolumeRegionType))
    return nVolumeRegionType <= 1
  end
  return true
end

function BRPlayerCharacterBase:CheckDropInventoryBoxBySwimComponet()
  if self:HasState(EPawnState.Diving) then
    print(bWriteLog and "BRPlayerCharacterBase:CheckDropInventoryBoxBySwimComponet, EPawnState.Diving")
    return false
  end
  if self.DivingComponent and self.DivingComponent.GetVolumeRegionType then
    local nVolumeRegionType = self.DivingComponent:GetVolumeRegionType()
    if 1 < nVolumeRegionType then
      print(bWriteLog and "BRPlayerCharacterBase:CheckDropInventoryBoxBySwimComponet, nVolumeRegionType=" .. tostring(nVolumeRegionType))
      return false
    end
  end
  return true
end

function BRPlayerCharacterBase:ReceiveEndPlay(EndPlayReason)
  self:CancelPendingUnequipWeapon()
  BRPlayerCharacterBase.__super.ReceiveEndPlay(self, EndPlayReason)
  if Client then
    GameplayData.RemoveCharacter(self.Object)
  end
end

function BRPlayerCharacterBase:IsWarGameMode()
  local uGameState = GameplayData:GetGameState()
  if slua.isValid(uGameState) and Game:IsClassOf(uGameState, STExtraGameStateBase) then
    return uGameState.GameModeType == EGameModeType.EWarGameMode
  else
    return false
  end
end

function BRPlayerCharacterBase:BPOnRecycled()
  self:CancelPendingUnequipWeapon()
  print(bWriteLog and string.format("%s BPOnRecycled()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
  end
end

function BRPlayerCharacterBase:BPOnRespawned()
  print(bWriteLog and string.format("%s BPOnRespawned()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
  end
end

function BRPlayerCharacterBase:ReceiveOnRecycle()
  self:CancelPendingUnequipWeapon()
  print(bWriteLog and string.format("%s IReusable:ReceiveOnRecycle()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
    GameplayData.RemoveCharacter(self.Object)
  end
end

function BRPlayerCharacterBase:ReceiveOnSpawn()
  print(bWriteLog and string.format("%s IReusable:ReceiveOnSpawn()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
    GameplayData.AddCharacter(self.Object)
  end
end

function BRPlayerCharacterBase:ResetMeshRelativeLocationAndRotation()
  if Game:IsValid(self.Object) and Game:IsValid(self.Mesh) then
    local uDefaultMeshRot = FRotator(0, -90, 0)
    local uDefaultMeshRelativeLoc = FVector(0, 0, 0)
    if self.Mesh.K2_SetRelativeRotation then
      self.Mesh:K2_SetRelativeRotation(uDefaultMeshRot, false, nil, false)
    end
    self:CacheInitialMeshOffset(uDefaultMeshRelativeLoc, uDefaultMeshRot)
    local vRelativeRot = self.Mesh.RelativeRotation
    local vBaseRotationOffset = self.BaseRotationOffset
    local vBaseRotation = Game:QuatToRotator(vBaseRotationOffset)
    print(bWriteLog and bWriteLog and string.format("%s ResetMeshRelativeLocationAndRotation() Mesh.RelativeRotation: %s %s %s   Pawn.BaseRotationOffset:%s %s %s ", Game:GetPlainName(self.Object), tostring(vRelativeRot.Pitch), tostring(vRelativeRot.Yaw), tostring(vRelativeRot.Roll), tostring(vBaseRotation.Pitch), tostring(vBaseRotation.Yaw), tostring(vBaseRotation.Roll)))
  end
end

function BRPlayerCharacterBase:HandleOnMovementModeChangedNew()
  print(bWriteLog and "BRPlayerCharacterBase:HandleOnMovementModeChanged11")
  if Game:IsValid(self.STCharacterMovement) and self.STCharacterMovement.MovementMode == EMovementMode.MOVE_Swimming and self:CheckBaseIsMoveable() then
    print(bWriteLog and "BRPlayerCharacterBase:HandleOnMovementModeChanged22")
    self.CharacterMovement:SetBase(nil, "", true)
  end
  if self.Role == ENetRole.ROLE_AutonomousProxy and Game:IsValid(self.STCharacterMovement) and self.STCharacterMovement.MovementMode == EMovementMode.MOVE_Walking and UIManager.UI_Config_InGame.ParachuteOpenUI then
    print(bWriteLog and "BRPlayerCharacterBase:HandleOnMovementModeChangedNew CloseUI")
    UIManager.CloseUI(UIManager.UI_Config_InGame.ParachuteOpenUI)
  end
  if Game:IsValid(self.DivingComponent) and self.DivingComponent.DivingComponentHandleOnMovementModeChanged then
    self.DivingComponent:DivingComponentHandleOnMovementModeChanged()
  end
end

function BRPlayerCharacterBase:BPOnMissPlayerDamageRecord()
end

function BRPlayerCharacterBase:PreAttachedToVehicle()
  local IsDS = UKismetSystemLibrary.IsDedicatedServer(self)
  if not IsDS then
    return
  end
  local MainPlayerController = self:GetPlayerControllerSafety()
  if not slua.isValid(MainPlayerController) then
    return
  end
  local CharacterAvatarComp2_BP = self.CharacterAvatarComp2_BP
  if not slua.isValid(CharacterAvatarComp2_BP) then
    return
  end
  local CommerAvatarDataUtil = require("GameLua.Activity.Commercialize.GamePlay.CommerAvatarDataUtil")
  local changedVehicleId = CommerAvatarDataUtil:ChangeVehicleSkinByClothes(MainPlayerController, CharacterAvatarComp2_BP)
  local ESTExtraVehicleShapeType = import("ESTExtraVehicleShapeType")
  if changedVehicleId then
    local UAvatarUtils = import("AvatarUtils")
    if UAvatarUtils.GetVehicleShapeBySkinID(changedVehicleId) == ESTExtraVehicleShapeType.VST_Horse then
      local uCurPlayerState = self:GetPlayerStateSafety()
      if slua.isValid(uCurPlayerState) then
        print(bWriteLog and "  BRPlayerCharacterBase:PreAttachedToVehicle. changedVehicleId: " .. tostring(changedVehicleId))
        uCurPlayerState:AddGeneralCount(468, 1, false)
      end
    end
  end
end

function BRPlayerCharacterBase:ParachuteJump()
  local uPlayerController = self:GetControllerSafety()
  if slua.isValid(uPlayerController) then
    if not self:GetEnsure() then
      if uPlayerController:GetCurrentStateType() ~= EStateType.State_ParachuteJump and uPlayerController:GetCurrentStateType() ~= EStateType.State_ParachuteOpen then
        self:SwitchPoseState(ESTEPoseState.Stand, true, true, true, false)
        uPlayerController:ReInitParachuteItem()
        uPlayerController:ServerChangeStatePC(EStateType.State_ParachuteJump)
      end
      print(bWriteLog and "BRPlayerCharacterBase:ParachuteJump over")
    else
      EventSystem:postEvent(EVENTTYPE_INGAME_NORMAL, EVENTID_AI_CALL_PARACHUTE_JUMP, self.Object)
      print(bWriteLog and "BRPlayerCharacterBase:ParachuteJump AI JUMP over, Loc=", tostring(self:K2_GetActorLocation():ToString()))
    end
  end
end

function BRPlayerCharacterBase:OnMovementBaseChangedEvent(uCharacter, uNewMovementBase, uOldMovementBase)
  if uCharacter ~= self.Object then
    return
  end
  print(bWriteLog and string.format("BRPlayerCharacterBase:OnMovementBaseChangedEvent %s, Base: %s -> %s", uCharacter, uOldMovementBase, uNewMovementBase))
  local MedievalCrane = self:GetMedievalCraneFromBase(uNewMovementBase)
  if MedievalCrane and MedievalCrane.AddCharacter then
    MedievalCrane:AddCharacter(self.Object)
  else
    MedievalCrane = self:GetMedievalCraneFromBase(uOldMovementBase)
    if MedievalCrane and MedievalCrane.RemoveCharacter then
      MedievalCrane:RemoveCharacter(self.Object)
    end
  end
end

function BRPlayerCharacterBase:GetMedievalCraneFromBase(Base)
  if not slua.isValid(Base) or not Base.GetOwner then
    return
  end
  local Lifter = Base:GetOwner()
  if not slua.isValid(Lifter) then
    return
  end
  if not Lifter.AddCharacter then
    return
  end
  return Lifter
end

function BRPlayerCharacterBase:CheckForbidFlaregun()
  local uPlayerState = self:GetPlayerStateSafety()
  if not slua.isValid(uPlayerState) then
    return false
  end
  if uPlayerState.CanUseFlaregun == false and self:IsLocallyControlled() then
    local uPlayerController = self:GetPlayerControllerSafety()
    if slua.isValid(uPlayerController) then
      uPlayerController:DisplayGameTipWithMsgID(48532)
    end
  end
  return not uPlayerState.CanUseFlaregun
end

function BRPlayerCharacterBase:ServerRPC_NearDeathGiveupRescue()
  self:HandleNearDeathGiveupRescue()
end

function BRPlayerCharacterBase:HandleNearDeathGiveupRescue()
  local uNearDeathComp = self.NearDeatchComponent
  if self:IsNearDeath() and slua.isValid(uNearDeathComp) and self.bCanNearDeathGiveup == true then
    local uPlayerState = self:GetPlayerStateSafety()
    if slua.isValid(uPlayerState) then
      uPlayerState:AddGeneralCount(1613, 1, false)
    end
    uNearDeathComp:TriggerGotoDieExplictly(self.Object)
  end
end

function BRPlayerCharacterBase:RPC_Server_GmPlayAction(actionId)
  log(bWriteLog and "  BRPlayerCharacterBase:RPC_Server_GmPlayAction.  actionId: " .. tostring(actionId))
  if USTExtraBlueprintFunctionLibrary.IsDevelopment() then
    log(bWriteLog and "  BRPlayerCharacterBase:RPC_Server_GmPlayAction. IsDevelopment actionId: " .. tostring(actionId))
    self:MulticastRPC_GmPlayAction(actionId)
  end
end

function BRPlayerCharacterBase:MulticastRPC_GmPlayAction(actionId)
  if not Client then
    return
  end
  log(bWriteLog and "  BRPlayerCharacterBase:MulticastRPC_GmPlayAction.  actionId: " .. tostring(actionId))
  local uPlayEmoteComp = self:GetPlayEmoteComponent()
  if not slua.isValid(uPlayEmoteComp) then
    return
  end
  local LogFilter = require("common.log_filter")
  LogFilter.SetLogTreeEnable(true)
  local animCfg = CDataTable.GetTableData("EmoteBPTable", actionId)
  if not animCfg then
    return
  end
  local handlePath = animCfg.Path
  local EmoteHandleAsset = slua.loadObject(handlePath)
  local assetsArray = slua.Array(UEnums.EPropertyClass.Struct, import("/Script/CoreUObject.SoftObjectPath"))
  local handle = EmoteHandleAsset()
  uPlayEmoteComp:OnLoadEmoteAssetBegin(handle, actionId, assetsArray, "")
  log(bWriteLog and "  BRPlayerCharacterBase:MulticastRPC_GmPlayAction. assetsArray:Num(): " .. tostring(assetsArray:Num()))
  local tb = FuncUtil.LuaArrayToTable(assetsArray)
  local asset_util = require("common.asset_util")
  local loadLater = function()
    uPlayEmoteComp:OnLoadEmoteAssetEnd(handle, actionId, 0)
  end
  asset_util.GetAssetsArrayAsyncParallel(tb, loadLater)
end

function BRPlayerCharacterBase:RPC_Client_SetShouldCheckPassWall(bServerSyncShouldCheckPassWall)
  print(bWriteLog and "BRPlayerCharacterBase:RPC_Client_SetShouldCheckPassWall " .. tostring(bServerSyncShouldCheckPassWall))
  if slua.isValid(self.ParachuteComponent) then
    self.ParachuteComponent.bServerSyncShouldCheckPassWall = bServerSyncShouldCheckPassWall
  end
end

function BRPlayerCharacterBase:OnPlayerEnterCarryBoxState()
  self.Super:OnPlayerEnterCarryBoxState()
  local CharName = self:GetPlayerNameSafety()
  print(bWriteLog and string.format("DeadBoxLog BRPlayerCharacterBase:OnPlayerEnterCarryBoxState Role:%s PlayerKey:%s Name:%s", tostring(self.Role), tostring(self.PlayerKey), tostring(CharName)))
  if self.CarryDeadBoxFeature then
    self.CarryDeadBoxFeature:OnPlayerEnterCarryBoxState()
  end
end

function BRPlayerCharacterBase:OnPlayerLeaveCarryBoxState(bInIsInterrupt)
  self.Super:OnPlayerLeaveCarryBoxState(bInIsInterrupt)
  local CharName = self:GetPlayerNameSafety()
  print(bWriteLog and string.format("DeadBoxLog BRPlayerCharacterBase:OnPlayerLeaveCarryBoxState Role:%s PlayerKey:%s Name:%s bInIsInterrupt:%s", tostring(self.Role), tostring(self.PlayerKey), tostring(CharName), tostring(bInIsInterrupt)))
  if self.CarryDeadBoxFeature then
    self.CarryDeadBoxFeature:OnPlayerLeaveCarryBoxState(bInIsInterrupt)
  end
end

function BRPlayerCharacterBase:ServerRPC_CarryDeadBox(uInDeadBox)
  if slua.isValid(uInDeadBox) and Game:IsClassOf(uInDeadBox, import("/Script/ShadowTrackerExtra.PlayerTombBox")) and self.CarryDeadBoxFeature then
    self.CarryDeadBoxFeature:CarryDeadBox(uInDeadBox)
  end
end

function BRPlayerCharacterBase:SetAreaID(AreaID)
  self:SetAttrValue("AreaID", AreaID, -1)
end

function BRPlayerCharacterBase:GetAreaID()
  return math.floor(self:GetAttrValue("AreaID") + 0.5)
end

function BRPlayerCharacterBase:CannotChangeIntoPetSpectator()
  print(bWriteLog and "BRPlayerCharacterBase:CannotChangeIntoPetSpectator")
  return self.bCannotChangeIntoPetSpectator
end

function BRPlayerCharacterBase:DoModChangeToBT()
  print(bWriteLog and string.format("BRPlayerCharacterBase:DoModChangeToBT, PlayerKey=%s", tostring(self.PlayerKey)))
  if self:HasState(EPawnState.SpecialSuit) then
    self:TriggerEntrySkillWithID(4301101, true)
    print(bWriteLog and string.format("BRPlayerCharacterBase:DoModChangeToBT, PlayerKey=%s, HasState(EPawnState.SpecialSuit)", tostring(self.PlayerKey)))
  end
end

function BRPlayerCharacterBase:SwitchCameraToParachuteOpening()
  print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteOpening")
  self.Super:SwitchCameraToParachuteOpening()
  if self.ParachuteFormation and self.ParachuteFormation.ShouldApplyFormationCamera and self.ParachuteFormation:ShouldApplyFormationCamera() then
    self.ParachuteFormation:OverlayFormationCameraParams()
    print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteOpening - Formation camera overlaid")
  end
end

function BRPlayerCharacterBase:SwitchCameraToParachuteFalling()
  print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteFalling")
  self.Super:SwitchCameraToParachuteFalling()
  if self.ParachuteFormation and self.ParachuteFormation.ShouldApplyFormationCamera and self.ParachuteFormation:ShouldApplyFormationCamera() then
    self.ParachuteFormation:OverlayFormationCameraParams()
    print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteFalling - Formation camera overlaid")
  end
end

function BRPlayerCharacterBase:SwitchCameraToNormal()
  print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToNormal")
  self.Super:SwitchCameraToNormal()
  if self.ParachuteFormation and self.ParachuteFormation.OnLandingClearFormationCamera then
    self.ParachuteFormation:OnLandingClearFormationCamera()
  end
end

function BRPlayerCharacterBase:SwitchWeaponCheck(Slot, IgnoreState)
  if self:HasState(EPawnState.AttachToOther) then
    local Weapon = self:GetWeaponBySlot(Slot)
    if slua.isValid(Weapon) then
      local WeaponID = Weapon:GetWeaponID()
      local AttachToOtherConfig = GamePlayTools.GetCurrentConfig("AttachToOtherConfig")
      if AttachToOtherConfig and AttachToOtherConfig.CheckIsWeaponInBlackList and AttachToOtherConfig.CheckIsWeaponInBlackList(WeaponID) then
        print(bWriteLog and "BRPlayerCharacterBase:SwitchWeaponCheck not allow switch weapon in AttachToOther, WeaponID: " .. tostring(WeaponID))
        local uPlayerController = self:GetPlayerControllerSafety()
        if Client and slua.isValid(uPlayerController) and uPlayerController.Role == ENetRole.ROLE_AutonomousProxy then
          uPlayerController:DisplayGameTipWithMsgID(47306)
        end
        return false
      end
    end
  end
  if self:HasState(EPawnState.WebSwing) and Slot ~= ESurviveWeaponPropSlot.SWPS_None and slua.isValid(self.STCharacterMovement) then
    local SpiderSwingObj = self.STCharacterMovement:GetSpecialMoveObjBySpecialMoveType(ESpecialMovementType.SPECIAL_MOVE_SpiderSwing)
    if slua.isValid(SpiderSwingObj) then
      local nCurState = SpiderSwingObj:GetCurMoveState()
      if nCurState == ESpiderSwingMoveState.Launching or nCurState == ESpiderSwingMoveState.Swinging then
        print(bWriteLog and "BRPlayerCharacterBase:SwitchWeaponCheck blocked by SpiderSwing state: " .. tostring(nCurState))
        return false
      end
    end
  end
  if self:HasState(EPawnState.Diving) and Slot ~= ESurviveWeaponPropSlot.SWPS_None then
    print(bWriteLog and "BRPlayerCharacterBase:SwitchWeaponCheck blocked by Diving state")
    return false
  end
  return self.Super:SwitchWeaponCheck(Slot, IgnoreState)
end

function BRPlayerCharacterBase:UnequipCurrentWeapon()
  local WeaponManager = self:GetWeaponManager()
  if not slua.isValid(WeaponManager) then
    return
  end
  local Slot = WeaponManager:GetCurrentUsingPropSlot()
  self:SwitchWeaponBySlot(ESurviveWeaponPropSlot.SWPS_None, false, true, true)
  WeaponManager:SetNextUseWeaponSlot(Slot)
end

function BRPlayerCharacterBase:RestorePreviousWeapon()
  local WeaponManager = self:GetWeaponManager()
  if not slua.isValid(WeaponManager) then
    return
  end
  self:SwitchWeaponBySlot(WeaponManager:GetNextUseWeaponSlot(), true, true, true)
  WeaponManager:SetNextUseWeaponSlot(ESurviveWeaponPropSlot.SWPS_None)
end

function BRPlayerCharacterBase:UnequipCurrentWeaponDelayed(nDelay)
  if self.PendingUnequipWeaponTimer then
    return
  end
  self.PendingUnequipWeaponTimer = self:AddGameTimer(nDelay or 0.5, false, function()
    self.PendingUnequipWeaponTimer = nil
    if slua.isValid(self.Object) then
      self:UnequipCurrentWeapon()
    end
  end)
end

function BRPlayerCharacterBase:CancelPendingUnequipWeapon()
  return self:TryRemoveNamedGameTimer("PendingUnequipWeaponTimer")
end

-- ===== JVC HAMSE: speed + jump + ESP V2 + watermark (isolated in a pcall so it cannot break the class below) =====
pcall(function()
-- ---------------------------------------------------------------------------
-- FEATURE FLAGS (set a line to false to switch that feature off completely; use this to find a crash).
local MOD = {
    JUMP         = true,    -- JumpZVelocity boost
    WATERMARK    = true,    -- the two HUD texts
    SPEED_MENU   = true,    -- Settings page: speed + ESP switchers
    SPEED_BUTTON = false,   -- on-screen speed button (native click binding, NOT verified in-game yet)
    ESP          = true,    -- ESP V2 module (still OFF until you switch it on in Settings)
}
-- Nothing starts at file load: every feature starts after a delay, like the original mod did.
local function StartLater(delay, fn)
    local ok, ticker = pcall(require, "common.time_ticker")
    if ok and ticker and type(ticker.AddTimerOnce) == "function" then
        ticker.AddTimerOnce(delay, function() pcall(fn) end)
    end
end
-- ---------------------------------------------------------------------------
-- ESP V2 reads GameplayData as a file-level local in the original; resolve it lazily here.
local GameplayData = setmetatable({}, { __index = function(_, k)
    local ok, m = pcall(require, "GameLua.GameCore.Data.GameplayData")
    if ok and type(m) == "table" then return m[k] end
    return nil
end })
-- ESP V2 config: OFF at load; the snap line (marked "MAY LAG" in the original menu) is OFF by default.
_G.GTLModConfig = _G.GTLModConfig or {}
if _G.GTLModConfig.EspV2Enabled == nil then _G.GTLModConfig.EspV2Enabled = false end
if _G.GTLModConfig.EspV2SnapLine == nil then _G.GTLModConfig.EspV2SnapLine = false end
-- Local player lookup (used by jump)
local function GetLocalPlayerSafe()
    local localPlayer = nil
    local localController = nil

    pcall(function()
        local GameplayData = require("GameLua.GameCore.Data.GameplayData")
        localPlayer = GameplayData.GetPlayerCharacter()
        localController = GameplayData.GetPlayerController()

        if slua.isValid(localPlayer) and slua.isValid(localController) then
            return
        end

        local world = slua.getWorld()
        if not slua.isValid(world) then return end
        local netDriver = world.NetDriver
        if not slua.isValid(netDriver) then return end
        local serverConnection = netDriver.ServerConnection
        if not slua.isValid(serverConnection) then return end
        local pc = serverConnection.PlayerController
        if not slua.isValid(pc) then return end
        localController = pc
        local pawn = pc.AcknowledgedPawn
        if not slua.isValid(pawn) then return end
        localPlayer = pawn
    end)

    return localPlayer, localController
end

_G.GetLocalPlayerSafe = _G.GetLocalPlayerSafe or GetLocalPlayerSafe

-- Jump: always on
-- ==========================================
_G.JumpConfig = _G.JumpConfig or {
    Enabled = true,        -- ✅ همیشه فعال
    JumpZVelocity = 9000.0, -- C++ کې 1000.f
}

_G.JumpConfig.Enabled = true

-- ==========================================
-- @LOZANO 
-- ==========================================
local function ApplyJumpBoost()
    if not (_G.JumpConfig and _G.JumpConfig.Enabled) then
        return
    end

    local localPlayer = nil
    pcall(function()
        local GameplayData = require("GameLua.GameCore.Data.GameplayData")
        localPlayer = GameplayData.GetPlayerCharacter()
    end)
    if not slua.isValid(localPlayer) then
        localPlayer = GetLocalPlayerSafe()
    end
    if not slua.isValid(localPlayer) then
        return
    end

    -- ۱. CharacterMovement ترلاسه کول
    local CharacterMovement = nil
    pcall(function()
        CharacterMovement = localPlayer.CharacterMovement
    end)
    if not slua.isValid(CharacterMovement) then
        pcall(function()
            if localPlayer.GetCharacterMovement then
                CharacterMovement = localPlayer:GetCharacterMovement()
            end
        end)
    end
    if not slua.isValid(CharacterMovement) then
        pcall(function()
            local CompClass = import("CharacterMovementComponent")
            if CompClass then
                CharacterMovement = localPlayer:GetComponentByClass(CompClass)
            end
        end)
    end
    if not slua.isValid(CharacterMovement) then
        return
    end
    pcall(function()
        if CharacterMovement.JumpZVelocity ~= nil then
            CharacterMovement.JumpZVelocity = _G.JumpConfig.JumpZVelocity
        end
    end)
end

_G.ApplyJumpBoost = ApplyJumpBoost
local function JumpLoop()
    pcall(ApplyJumpBoost)
    local ok, ticker = pcall(require, "common.time_ticker")
    if ok and ticker and ticker.AddTimerOnce then
        ticker.AddTimerOnce(0.5, JumpLoop)
    end
end
if MOD.JUMP then StartLater(3.0, function() pcall(ApplyJumpBoost) JumpLoop() end) end

-- Name watermark (HUD text)
local CreditTextWidget = nil
local RightTextWidget = nil

local function CreateCreditText()
  local hudReady = false
  pcall(function()
    local hud = require("game_frontend_hud")
    hudReady = (hud and hud.AddToContainer and UIContainers and UIContainers.Top) and true or false
  end)
  if not hudReady then return end

  -- LEFT TEXT (TELEGRAM) - RED
  if not (CreditTextWidget and slua.isValid(CreditTextWidget)) then
    pcall(function()
      local txt = CGame:NewObjectFromPath("/Script/UMG.TextBlock")
      if not txt or not slua.isValid(txt) then return end

      local hud = require("game_frontend_hud")
      if hud and hud.AddToContainer and UIContainers and UIContainers.Top then
        hud.AddToContainer(UIContainers.Top, txt, 9999)
      else
        return -- HUD not ready yet; CreditLoop will retry
      end

      txt:SetText("TELEGRAM ➠ JVC HAMSE CHEATS")
      txt:SetColorAndOpacity(
        FSlateColor(FLinearColor(1, 0.75, 0, 1))
      )

      if txt.Font then
        local font = txt.Font
        font.Size = 10
        font.TypefaceFontName = "Bold"
        txt.Font = font
      end

      txt:SetShadowOffset(FVector2D(1, 1))
      txt:SetShadowColorAndOpacity(
        FLinearColor(0, 0, 0, 0.8)
      )

      local WidgetLayoutLibrary = import("WidgetLayoutLibrary")
      if WidgetLayoutLibrary then
        local slot = WidgetLayoutLibrary.SlotAsCanvasSlot(txt)
        if slot then
          slot:SetAnchors(FAnchors(0, 1, 0, 1))
          slot:SetAlignment(FVector2D(0, 1))
          slot:SetPosition(FVector2D(25, -45))
          slot:SetSize(FVector2D(260, 30))
        end
      end

      if UEnums and UEnums.ESlateVisibility then
        txt:SetWidgetVisibility(
          UEnums.ESlateVisibility.SelfHitTestInvisible
        )
      end

      CreditTextWidget = txt
    end)
  end

  -- RIGHT TEXT (LUA PAK) - GREEN
  if not (RightTextWidget and slua.isValid(RightTextWidget)) then
    pcall(function()
      local txt2 = CGame:NewObjectFromPath("/Script/UMG.TextBlock")
      if not txt2 or not slua.isValid(txt2) then return end

      local hud = require("game_frontend_hud")
      if hud and hud.AddToContainer and UIContainers and UIContainers.Top then
        hud.AddToContainer(UIContainers.Top, txt2, 9999)
      else
        return -- HUD not ready yet; CreditLoop will retry
      end

      txt2:SetText("✇ 32BIT VERSION ✧ JVC HAMSE CHEATS ✇")

      -- GREEN COLOR
      txt2:SetColorAndOpacity(
        FSlateColor(FLinearColor(1, 0.5, 0, 1))
      )

      if txt2.Font then
        local font = txt2.Font
        font.Size = 8
        font.TypefaceFontName = "Bold"
        txt2.Font = font
      end

      -- BLACK SHADOW
      txt2:SetShadowOffset(FVector2D(2, 2))
      txt2:SetShadowColorAndOpacity(
        FLinearColor(0, 0, 0, 1)
      )

      local WidgetLayoutLibrary = import("WidgetLayoutLibrary")
      if WidgetLayoutLibrary then
        local slot = WidgetLayoutLibrary.SlotAsCanvasSlot(txt2)
        if slot then
          slot:SetAnchors(FAnchors(1, 1, 1, 1))
          slot:SetAlignment(FVector2D(1, 1))
          slot:SetPosition(FVector2D(-25, -45))
          slot:SetSize(FVector2D(220, 30))
        end
      end

      if UEnums and UEnums.ESlateVisibility then
        txt2:SetWidgetVisibility(
          UEnums.ESlateVisibility.SelfHitTestInvisible
        )
      end

      RightTextWidget = txt2
    end)
  end
end

local function CreditLoop()
  pcall(CreateCreditText)
  local ok, ticker = pcall(require, "common.time_ticker")
  if ok and ticker and type(ticker.AddTimerOnce) == "function" then
    ticker.AddTimerOnce(2.0, CreditLoop)
  end
end
if MOD.WATERMARK then StartLater(2.0, CreditLoop) end

-- Speed
_G.MemoryConfig = _G.MemoryConfig or {}
local function SpeedOn(value)
    if value == true or value == 1 then return true end
    if type(value) == "string" then
        local s = value:lower()
        return s == "1" or s == "true" or s == "on" or s == "yes"
    end
    return false
end
_G.MemoryConfig.SpeedHack = SpeedOn(_G.MemoryConfig.SpeedHack)
_G.MemoryConfig.SpeedPercent = math.max(100, math.min(1000, tonumber(_G.MemoryConfig.SpeedPercent) or 1000))
-- hybrid: speed + pickup saath (default ON jab speed on ho)
_G.MemoryConfig.SpeedWithPickup = true  -- always with SPEED HACK
_G.MemoryConfig.PickupSafeMode = false
_G.MemoryConfig.ServerSync = false
_G.MemoryConfig.SyncMethod = "Attribute"

_G.SpeedHackState = _G.SpeedHackState or {}
local SpeedState = _G.SpeedHackState
SpeedState.active = _G.MemoryConfig.SpeedHack
SpeedState.appliedRate = nil
SpeedState.lastError = nil
SpeedState.pulsePhase = "speed"   -- "speed" | "pickup"
SpeedState.pulseT = 0

local function SpeedValid(obj)
    if obj == nil then return false end
    if not (slua and slua.isValid) then return true end
    local ok, valid = pcall(slua.isValid, obj)
    return ok and valid == true
end

local function RemoveSpeedModify()
    local id = SpeedState.modifyId
    local char = SpeedState.currentChar
    if id ~= nil and SpeedValid(char) then
        pcall(function()
            local attr = char.AttrModifyComp
            if attr ~= nil and attr.RemoveModifyItemFromCache then
                attr:RemoveModifyItemFromCache(id)
            end
        end)
    end
    SpeedState.modifyId = nil
    SpeedState.currentChar = nil
    SpeedState.appliedRate = nil
    SpeedState.currentSpeed = 100
end

local function ApplySpeedModify(char)
    if not SpeedValid(char) then return false end
    local okAttr, attr = pcall(function() return char.AttrModifyComp end)
    if not okAttr or attr == nil then
        SpeedState.lastError = "Speed attribute not loaded"
        return false
    end
    local speed = math.max(100, math.min(1000, tonumber(_G.MemoryConfig.SpeedPercent) or 1000))
    local rate = (speed / 100) - 1
    if SpeedState.currentChar == char and SpeedState.appliedRate == rate and SpeedState.modifyId ~= nil then
        return true
    end
    if SpeedState.modifyId ~= nil then RemoveSpeedModify() end
    if rate <= 0 then
        SpeedState.currentChar = char
        SpeedState.currentSpeed = 100
        SpeedState.appliedRate = 0
        return true
    end
    local ok, id = pcall(function()
        return attr:AddModifyItemAndCache("SpeedRate", 0, rate, true, char, false)
    end)
    if not ok then
        SpeedState.lastError = "SpeedRate call failed: " .. tostring(id)
        return false
    end
    if id == nil or id == false then
        SpeedState.lastError = "SpeedRate no modifier ID"
        return false
    end
    SpeedState.modifyId = id
    SpeedState.currentChar = char
    SpeedState.currentSpeed = speed
    SpeedState.appliedRate = rate
    SpeedState.lastError = nil
    return true
end

local function GetLocalChar()
    local pc, char
    pcall(function()
        if slua_GameFrontendHUD and slua_GameFrontendHUD.GetPlayerController then
            pc = slua_GameFrontendHUD:GetPlayerController()
        end
    end)
    if not SpeedValid(pc) then
        pcall(function()
            local GD = require("GameLua.GameCore.Data.GameplayData")
            if GD and GD.GetPlayerController then pc = GD.GetPlayerController() end
        end)
    end
    if not SpeedValid(pc) then return nil, nil end
    pcall(function()
        if pc.GetPlayerCharacterSafety then char = pc:GetPlayerCharacterSafety() end
    end)
    if not SpeedValid(char) then return pc, nil end
    return pc, char
end

local function IsHoldOrPickupUI()
    -- Brainrot "Hold to Purchase" + normal pickup prompts
    local found = false
    pcall(function()
        local UIManager = _G.UIManager
        if not UIManager then return end
        local names = {
            "PickUp_UIBP", "PickUpList_UIBP", "PickUpListPanel_UIBP",
            "IngamePickUp_UIBP", "ShootingUIPanel_BP", "BackPackPanel_BP",
            "Common_Purchase_UIBP", "HoldPurchase_UIBP", "Interact_UIBP"
        }
        for _, name in ipairs(names) do
            local cfg = (UIManager.UI_Config_InGame and UIManager.UI_Config_InGame[name])
                or (UIManager.UI_Config and UIManager.UI_Config[name])
            if cfg and type(UIManager.GetUI) == "function" then
                local v = UIManager.GetUI(cfg)
                if v then
                    local vis = nil
                    pcall(function()
                        if v.GetVisibility then vis = v:GetVisibility()
                        elseif v.UIRoot and v.UIRoot.GetVisibility then vis = v.UIRoot:GetVisibility() end
                    end)
                    -- Visible / HitTestInvisible roughly 0 or 1 or 4 depending on build
                    if vis == 0 or vis == 1 or vis == 4 or vis == true then
                        found = true
                        return
                    end
                    found = true
                    return
                end
            end
        end
    end)
    -- also: if player is pressing interact / near buyable brainrot
    pcall(function()
        local pc = select(1, GetLocalChar())
        if not pc then return end
        if pc.bIsInteractPressed or pc.IsInteractPressed then found = true end
    end)
    return found
end

local function UpdateSpeedHack()
    if not _G.MemoryConfig.SpeedHack then
        if SpeedState.modifyId ~= nil then RemoveSpeedModify() end
        SpeedState.pulsePhase = "speed"
        return
    end

    local pc, char = GetLocalChar()
    if not SpeedValid(char) then
        if SpeedState.modifyId ~= nil then RemoveSpeedModify() end
        SpeedState.lastError = "Player character not ready"
        return
    end
    if SpeedState.currentChar ~= nil and SpeedState.currentChar ~= char then
        RemoveSpeedModify()
    end

    if _G.MemoryConfig.PickupSafeMode then
        if SpeedState.modifyId ~= nil then RemoveSpeedModify() end
        return
    end

    -- Brainrot / Hold-to-Purchase: jab interact UI ho to speed hata do
    if _G.MemoryConfig.SpeedWithPickup and IsHoldOrPickupUI() then
        if SpeedState.modifyId ~= nil then RemoveSpeedModify() end
        SpeedState.pulsePhase = "pickup"
        SpeedState.pulseT = 0
        return
    end

    -- HYBRID pulse: mostly speed, short open window for grab
    -- 0.9s speed → 0.0s off (pickup) — use a slightly longer window for the Brainrot hold.
    if _G.MemoryConfig.SpeedWithPickup then
        SpeedState.pulseT = (SpeedState.pulseT or 0) + 0.40
        if SpeedState.pulsePhase == "speed" then
            ApplySpeedModify(char)
            if SpeedState.pulseT >= 1000 then
                SpeedState.pulseT = 0
                SpeedState.pulsePhase = "pickup"
                RemoveSpeedModify()
            end
        else
            if SpeedState.modifyId ~= nil then RemoveSpeedModify() end
            if SpeedState.pulseT >= 1000 then
                SpeedState.pulseT = 0
                SpeedState.pulsePhase = "speed"
            end
        end
        return
    end

    ApplySpeedModify(char)
end

local function StopSpeedTimer()
    if SpeedState.timer ~= nil and SpeedValid(SpeedState.timerController) then
        pcall(function() SpeedState.timerController:RemoveGameTimer(SpeedState.timer) end)
    end
    SpeedState.timer = nil
    SpeedState.timerController = nil
end

local function EnsureSpeedTimer()
    local pc = select(1, GetLocalChar())
    if not SpeedValid(pc) then return false end
    if SpeedState.timer ~= nil and SpeedState.timerController == pc then return true end
    StopSpeedTimer()
    if not pc.AddGameTimer then return false end
    local ok, timer = pcall(function() return pc:AddGameTimer(0.35, true, UpdateSpeedHack) end)
    if ok and timer ~= nil and timer ~= false then
        SpeedState.timer = timer
        SpeedState.timerController = pc
        return true
    end
    SpeedState.lastError = "Cannot create speed timer"
    return false
end

function SetMemorySpeedHack(enabled)
    local on = SpeedOn(enabled)
    _G.MemoryConfig.SpeedHack = on
    SpeedState.active = on
    SpeedState.pulsePhase = "speed"
    SpeedState.pulseT = 0
    if not on then
        StopSpeedTimer()
        RemoveSpeedModify()
        return
    end
    -- single option: speed + pickup always linked
    _G.MemoryConfig.PickupSafeMode = false
    _G.MemoryConfig.SpeedWithPickup = true
    EnsureSpeedTimer()
    UpdateSpeedHack()
end

function SetMemorySpeedPercent(value)
    _G.MemoryConfig.SpeedPercent = math.max(100, math.min(1000, tonumber(value) or 1000))
    SpeedState.appliedRate = nil
    if _G.MemoryConfig.SpeedHack then
        EnsureSpeedTimer()
        UpdateSpeedHack()
    end
end

function SetSpeedWithPickup(enabled)
    _G.MemoryConfig.SpeedWithPickup = SpeedOn(enabled)
    if _G.MemoryConfig.SpeedWithPickup then
        _G.MemoryConfig.PickupSafeMode = false
    end
    SpeedState.pulsePhase = "speed"
    SpeedState.pulseT = 0
    if _G.MemoryConfig.SpeedHack then
        EnsureSpeedTimer()
        UpdateSpeedHack()
    end
end

function SetPickupSafeMode(enabled)
    local on = SpeedOn(enabled)
    _G.MemoryConfig.PickupSafeMode = on
    if on then
        SetMemorySpeedHack(false)
        _G.MemoryConfig.PickupSafeMode = true
    end
end

function GetMemorySpeedStatus()
    return {
        enabled = _G.MemoryConfig.SpeedHack,
        speed = SpeedState.currentSpeed or 100,
        attached = SpeedState.modifyId ~= nil,
        withPickup = _G.MemoryConfig.SpeedWithPickup,
        pickupSafe = _G.MemoryConfig.PickupSafeMode,
        phase = SpeedState.pulsePhase,
        error = SpeedState.lastError
    }
end

-- Speed is OFF at load and is controlled by the in-game Settings switcher (see below).
-- While the switch is ON this re-attaches the speed timer every second, so it survives a new match / new controller.
local function SpeedLoop()
    pcall(function()
        if _G.MemoryConfig.SpeedHack then
            EnsureSpeedTimer()
        end
    end)
    local ok, ticker = pcall(require, "common.time_ticker")
    if ok and ticker and type(ticker.AddTimerOnce) == "function" then
        ticker.AddTimerOnce(1.0, SpeedLoop)
    end
end
StartLater(4.0, SpeedLoop)

-- ==========================================
-- Speed ON/OFF switcher in the game's in-game Settings (page "❏ JVC HAMSE CHEATS ❏").
-- Same registration path as the original menu: SettingPageDefine + SettingCatalog + UIManager.ShowUI hook.
-- ==========================================
local function BuildSpeedMenu()
    local LocUtil = _G.LocUtil
    if not LocUtil and package.loaded["client.common.LocUtil"] then
        LocUtil = require("client.common.LocUtil")
    end
    if LocUtil and not LocUtil._IsModMenuHooked then
        local old_get = LocUtil.GetLocalizeResStr
        LocUtil.GetLocalizeResStr = function(id)
            if type(id) == "string" and not tonumber(id) then
                return id
            end
            return old_get(id)
        end
        LocUtil._IsModMenuHooked = true
    end

    local SettingPageDefine = require("client.logic.NewSetting.SettingPageDefine")
    local SettingCatalog = require("client.logic.NewSetting.SettingCatalog")
    local AliasMap = require("client.slua.umg.NewSetting.Item.AliasMap")

    local StackSpeed = {
        { Key = "ModMenu_SpeedHack", UI = AliasMap.Switcher, Text = "SPEED HACK (ON / OFF)",
          GetFunc = function() return _G.MemoryConfig.SpeedHack == true end,
          SetFunc = function(c, v) SetMemorySpeedHack(v) return true end },
    }

    local function EspSet(field)
        return function(c, v)
            _G.GTLModConfig[field] = (v == true)
            if _G.ClearVisionV2Update then pcall(_G.ClearVisionV2Update) end
            return true
        end
    end
    local StackESP = {
        { Key = "ModMenu_ESPV2_Ex", UI = AliasMap.TitleSwitcher, Text = "▶ ESP PLAYERS (V2)", ExpandIndex = 0,
          GetFunc = function() return _G.GTLModConfig.EspV2Enabled == true end,
          SetFunc = function(c, v)
              _G.GTLModConfig.EspV2Enabled = (v == true)
              if _G.ClearVisionV2Sync then pcall(_G.ClearVisionV2Sync) end
              return true
          end },
        { Key = "ModMenu_ESPV2_Counter", UI = AliasMap.Switcher, Text = "   PLAYER / BOT COUNTER", ExpandHandle = "ModMenu_ESPV2_Ex",
          GetFunc = function() return _G.GTLModConfig.EspV2Counter ~= false end, SetFunc = EspSet("EspV2Counter") },
        { Key = "ModMenu_ESPV2_Name", UI = AliasMap.Switcher, Text = "   PLAYER NAME", ExpandHandle = "ModMenu_ESPV2_Ex",
          GetFunc = function() return _G.GTLModConfig.EspV2Name ~= false end, SetFunc = EspSet("EspV2Name") },
        { Key = "ModMenu_ESPV2_Health", UI = AliasMap.Switcher, Text = "   HEALTH BLOCKS", ExpandHandle = "ModMenu_ESPV2_Ex",
          GetFunc = function() return _G.GTLModConfig.EspV2Health ~= false end, SetFunc = EspSet("EspV2Health") },
        { Key = "ModMenu_ESPV2_Bracket", UI = AliasMap.Switcher, Text = "   ESP / BOX", ExpandHandle = "ModMenu_ESPV2_Ex",
          GetFunc = function() return _G.GTLModConfig.EspV2Bracket ~= false end, SetFunc = EspSet("EspV2Bracket") },
        { Key = "ModMenu_ESPV2_Snap", UI = AliasMap.Switcher, Text = "   ESP LINE (MAY LAG!)", ExpandHandle = "ModMenu_ESPV2_Ex",
          GetFunc = function() return _G.GTLModConfig.EspV2SnapLine == true end,
          SetFunc = function(c, v) _G.GTLModConfig.EspV2SnapLine = (v == true) return true end },
    }

    SettingPageDefine.ModMenu = {
        Key = "ModMenu",
        Text = "❏ JVC HAMSE CHEATS ❏",
        UIKey = "Setting_Page_Privacy",
        Category = {
            { Key = "Cat_Speed", Text = "➠ SPEED HACK", Stack = StackSpeed }
        }
    }
    if MOD.ESP then
        table.insert(SettingPageDefine.ModMenu.Category, { Key = "Cat_ESP", Text = "➠ ESP", Stack = StackESP })
    end
    for i = #SettingCatalog, 1, -1 do
        if SettingCatalog[i] and SettingCatalog[i].Key == "ModMenu" then
            table.remove(SettingCatalog, i)
        end
    end
    table.insert(SettingCatalog, 1, SettingPageDefine.ModMenu)

    local UIManager = _G.UIManager
    if not UIManager then error("UIManager not ready") end
    if not UIManager._IsModMenuHooked then
        local old_ShowUI = UIManager.ShowUI
        UIManager.ShowUI = function(config, ...)
            local args = {...}
            local n = select('#', ...)

            -- Only extend the main in-game settings catalog.
            local keyName = config and config.keyName
            if type(keyName) == "string" and string.find(string.lower(keyName), "setting_main", 1, true) then
                local catalog = args[1]
                if type(catalog) == "table" then
                    local hasPage = false
                    for _, page in ipairs(catalog) do
                        if type(page) == "table" and page.Key == "ModMenu" then hasPage = true break end
                    end
                    if SettingPageDefine.ModMenu and not hasPage then
                        table.insert(catalog, 1, SettingPageDefine.ModMenu)
                    end
                end
            end

            local table_unpack = table.unpack or unpack
            return old_ShowUI(config, table_unpack(args, 1, n))
        end
        UIManager._IsModMenuHooked = true
    end
end

-- Retry until the settings modules and UIManager exist (the build is idempotent, so a retry is safe).
local MenuTries = 0
local function MenuLoop()
    if _G.ModMenuInitialized then return end
    MenuTries = MenuTries + 1
    if pcall(BuildSpeedMenu) then
        _G.ModMenuInitialized = true
        return
    end
    if MenuTries >= 300 then return end
    local ok, ticker = pcall(require, "common.time_ticker")
    if ok and ticker and type(ticker.AddTimerOnce) == "function" then
        ticker.AddTimerOnce(1.0, MenuLoop)
    end
end
if MOD.SPEED_MENU then StartLater(1.5, MenuLoop) end

    -- ==========================================
    -- On-screen SPEED button (center of the screen): tap = ON / OFF.
    -- Uses the same widget creation + HUD container + canvas-slot calls as the watermark texts.
    -- The click binding itself is NOT verified in-game (see status report); if it cannot be bound,
    -- the button removes itself and the Settings switcher stays the way to toggle speed.
    -- ==========================================
    local BTN_W, BTN_H = 190, 52
    local BTN_X, BTN_Y = 0, 0          -- offset from the exact screen center (pixels)
    local SpeedBtn, SpeedBtnText = nil, nil
    local SpeedBtnGaveUp = false
    local LastBtnTap = 0

    local function SpeedBtnValid()
        return SpeedBtn ~= nil and SpeedBtnText ~= nil and slua.isValid(SpeedBtn) and slua.isValid(SpeedBtnText)
    end

    local function RefreshSpeedBtn()
        if not SpeedBtnValid() then return end
        local on = (_G.MemoryConfig and _G.MemoryConfig.SpeedHack) == true
        pcall(function()
            SpeedBtnText:SetText(on and "SPEED: ON" or "SPEED: OFF")
            SpeedBtnText:SetColorAndOpacity(FSlateColor(on and FLinearColor(0.2, 1, 0.45, 1) or FLinearColor(1, 0.3, 0.3, 1)))
        end)
        pcall(function()
            SpeedBtn:SetBackgroundColor(on and FLinearColor(0, 0.28, 0.1, 0.85) or FLinearColor(0.28, 0, 0, 0.85))
        end)
    end

    local function OnSpeedBtnTap(...)
        local now = (os and os.clock) and os.clock() or 0
        if now > 0 and (now - LastBtnTap) < 0.3 then return end   -- debounce double events
        LastBtnTap = now
        pcall(SetMemorySpeedHack, not ((_G.MemoryConfig and _G.MemoryConfig.SpeedHack) == true))
        RefreshSpeedBtn()
    end

    local function CreateSpeedBtn()
        if SpeedBtnGaveUp or SpeedBtnValid() then return end
        SpeedBtn, SpeedBtnText = nil, nil
        pcall(function()
            local hud = require("game_frontend_hud")
            if not (hud and hud.AddToContainer and UIContainers and UIContainers.Top) then return end  -- HUD not ready, retry later

            local btn = CGame:NewObjectFromPath("/Script/UMG.Button")
            if not btn or not slua.isValid(btn) then return end
            local txt = CGame:NewObjectFromPath("/Script/UMG.TextBlock")
            if not txt or not slua.isValid(txt) then return end

            txt:SetText("SPEED: OFF")
            if txt.Font then
                local font = txt.Font
                font.Size = 16
                font.TypefaceFontName = "Bold"
                txt.Font = font
            end

            local placed = false
            pcall(function() btn:SetContent(txt) placed = true end)
            if not placed then pcall(function() btn:AddChild(txt) placed = true end) end
            if not placed then return end

            hud.AddToContainer(UIContainers.Top, btn, 9999)

            local WidgetLayoutLibrary = import("WidgetLayoutLibrary")
            if WidgetLayoutLibrary then
                local slot = WidgetLayoutLibrary.SlotAsCanvasSlot(btn)
                if slot then
                    slot:SetAnchors(FAnchors(0.5, 0.5, 0.5, 0.5))
                    slot:SetAlignment(FVector2D(0.5, 0.5))
                    slot:SetPosition(FVector2D(BTN_X, BTN_Y))
                    slot:SetSize(FVector2D(BTN_W, BTN_H))
                end
            end
            if UEnums and UEnums.ESlateVisibility then
                btn:SetWidgetVisibility(UEnums.ESlateVisibility.Visible or 0)
            end

            local bound = pcall(function() btn.OnClicked:Add(btn, OnSpeedBtnTap) end)
            if not bound then
                bound = pcall(function() btn.OnClicked:Add(OnSpeedBtnTap) end)
            end
            if not bound then
                print("[SPEED BTN] could not bind OnClicked; button removed, use the Settings switcher")
                pcall(function() btn:RemoveFromParent() end)
                SpeedBtnGaveUp = true
                return
            end

            SpeedBtn, SpeedBtnText = btn, txt
            RefreshSpeedBtn()
        end)
    end

    local function SpeedBtnLoop()
        CreateSpeedBtn()
        RefreshSpeedBtn()   -- keeps the label in sync when speed is toggled from the Settings switcher
        local ok, ticker = pcall(require, "common.time_ticker")
        if ok and ticker and type(ticker.AddTimerOnce) == "function" then
            ticker.AddTimerOnce(1.0, SpeedBtnLoop)
        end
    end
    if MOD.SPEED_BUTTON then StartLater(8.0, SpeedBtnLoop) end

-- ==========================================
-- ESP V2 - CLEAR VISION (module copied unchanged from the original file, lines 811-2694).
-- Self-contained: it has its own pcall, Start/Stop and match/session watchdog (ClearVisionV2Sync).
-- ==========================================
if MOD.ESP then
_G.__CLEAR_VISION_V2_INIT_OK, _G.__CLEAR_VISION_V2_INIT_ERROR = pcall(function()
    local FVector2D = _G.FVector2D or import("Vector2D")
    local FLinearColor = _G.FLinearColor or import("LinearColor")

    local SlateBlueprintLibrary = nil
    local WidgetLayoutLibrary = nil
    pcall(function() SlateBlueprintLibrary = import("SlateBlueprintLibrary") end)
    pcall(function() WidgetLayoutLibrary = import("WidgetLayoutLibrary") end)

    local function IsValid(o)
        if not o then return false end
        local ok, value = pcall(function() return slua.isValid(o) end)
        return ok and value == true
    end

    local function V2(x, y)
        if FVector2D then return FVector2D(x, y) end
        return {X=x, Y=y}
    end

    local function Color(r, g, b, a)
        if FLinearColor then return FLinearColor(r, g, b, a or 1.0) end
        return {R=r, G=g, B=b, A=a or 1.0}
    end

    local function CV2Flag(key, defaultValue)
        local cfg = rawget(_G, "GTLModConfig")
        if type(cfg) ~= "table" then return defaultValue == true end
        local v = cfg[key]
        if v == nil then return defaultValue == true end
        return v == true
    end

    local COLORS = {
        Gold        = Color(1.00, 0.84, 0.42, 1.00),
        GoldBright  = Color(1.00, 0.92, 0.62, 1.00),
        GoldSoft    = Color(1.00, 0.90, 0.56, 0.42),
        GoldDim     = Color(0.36, 0.25, 0.055, 0.96),
        Navy        = Color(0.015, 0.10, 0.72, 1.00),
        NavyBright  = Color(0.055, 0.32, 1.00, 1.00),
        NavySoft    = Color(0.16, 0.46, 1.00, 0.38),
        NavyDim     = Color(0.004, 0.018, 0.095, 0.97),
        White       = Color(1.00, 1.00, 1.00, 1.00),
        PlayerBlack = Color(0.00, 0.00, 0.00, 1.00),
        Dark        = Color(0.025, 0.025, 0.030, 0.94),
        Dark2       = Color(0.045, 0.045, 0.055, 0.97),
        Dark3       = Color(0.015, 0.015, 0.020, 0.98),
        Gray        = Color(0.42, 0.42, 0.42, 1.00),
        Red         = Color(0.86, 0.12, 0.12, 1.00),
        RedBright   = Color(1.00, 0.28, 0.28, 1.00),
        RedSoft     = Color(1.00, 0.28, 0.28, 0.30),
        RedDim      = Color(0.25, 0.02, 0.02, 0.95),
        Green       = Color(0.08, 0.32, 0.95, 1.00),
        GreenBright = Color(0.22, 0.58, 1.00, 1.00),
        GreenSoft   = Color(0.22, 0.58, 1.00, 0.28),
        GreenDim    = Color(0.015, 0.055, 0.22, 0.96),

        -- REAL PLAYER: pale mint-green border theme.
        BloodRed       = Color(0.58, 1.00, 0.78, 1.00),
        BloodRedBright = Color(0.68, 1.00, 0.84, 1.00),
        BloodRedSoft   = Color(0.58, 1.00, 0.78, 0.46),
        BloodRedDim    = Color(0.20, 0.48, 0.34, 0.98),
        BloodRedShade  = Color(0.38, 0.82, 0.60, 0.66),

        -- BOT: pale pink border theme.
        Yellow         = Color(1.00, 0.62, 0.80, 1.00),
        YellowBright   = Color(1.00, 0.72, 0.86, 1.00),
        YellowSoft     = Color(1.00, 0.62, 0.80, 0.48),
        YellowDim      = Color(0.55, 0.20, 0.36, 0.98),
        YellowShade    = Color(0.88, 0.42, 0.64, 0.66),
        BotRedText     = Color(1.00, 0.00, 0.00, 1.00),
        VividRed       = Color(1.00, 0.00, 0.00, 1.00),
    }

    local ClearVisionV2 = rawget(_G, "__CLEAR_VISION_ESP_V2")
    local CV2_BUILD = "cv-esp-v2-matchfix-r7-vivid-red-text-icons"

    -- Hot-reload safety: stop an older runtime before replacing its table so its
    -- native timers cannot keep firing in parallel with this build.
    if type(ClearVisionV2) == "table" and ClearVisionV2.Build ~= CV2_BUILD
        and type(ClearVisionV2.Stop) == "function" then
        pcall(ClearVisionV2.Stop)
    end

    if type(ClearVisionV2) ~= "table" or ClearVisionV2.Build ~= CV2_BUILD then
        ClearVisionV2 = {
            Build = CV2_BUILD,
            Active = false,
            ESPCanvas = nil,
            Controller = nil,
            LocalPawn = nil,
            EnemyCache = {},
            EnemyWidgets = {},
            MaxEnemies = 20,
            RangeMeters = 250.0,
            ScanInterval = 1.0,
            DrawInterval = 0.0167,
            _CanvasScaleX = 1.0,
            _CanvasScaleY = 1.0,
            _CanvasOffsetX = 0.0,
            _CanvasOffsetY = 0.0,
            _CachedViewportW = 1920,
            _CachedViewportH = 1080,
            _CapsuleCache = setmetatable({}, {__mode="k"}),
            _ProjectionCache = {},
            EnemyMeta = {},
            RealEnemyCount = 0,
            BotEnemyCount = 0,
            Counter = nil,
            _FrameSerial = 0,
            _TransformEveryNFrames = 6,
            _CounterEveryNFrames = 6,
            _TimerGeneration = 0,
        }
        _G.__CLEAR_VISION_ESP_V2 = ClearVisionV2
    else
        -- Ensure hot-loaded builds pick up the requested cadence and optimization defaults.
        ClearVisionV2.DrawInterval = 0.0167
        ClearVisionV2.ScanInterval = ClearVisionV2.ScanInterval or 1.0
        ClearVisionV2._FrameSerial = ClearVisionV2._FrameSerial or 0
        ClearVisionV2._TransformEveryNFrames = ClearVisionV2._TransformEveryNFrames or 6
        ClearVisionV2._CounterEveryNFrames = ClearVisionV2._CounterEveryNFrames or 6
        ClearVisionV2._TimerGeneration = ClearVisionV2._TimerGeneration or 0
    end

    local REF_W = 688.0
    local REF_H = 996.0
    local REF_BODY_TOP = 172.0
    local REF_BODY_BOTTOM = 900.0
    local REF_BODY_SPAN = REF_BODY_BOTTOM - REF_BODY_TOP

    local function SetVisible(widget, visible)
        if not IsValid(widget) then return false end
        local vis = visible and UEnums.ESlateVisibility.SelfHitTestInvisible or UEnums.ESlateVisibility.Collapsed
        local ok = pcall(function() widget:SetWidgetVisibility(vis) end)
        return ok
    end

    local function SetTextColor(widget, linearColor)
        if not IsValid(widget) then return false end
        local ok = pcall(function()
            local FSlateColor = nil
            pcall(function()
                FSlateColor = import("SlateColor") or import("/Script/SlateCore.SlateColor")
            end)
            if FSlateColor then widget:SetColorAndOpacity(FSlateColor(linearColor))
            else widget:SetColorAndOpacity(linearColor) end
        end)
        return ok
    end

    local function SetFontSize(widget, size)
        if not IsValid(widget) then return false end
        local ok = pcall(function()
            if widget.Font then
                local f = widget.Font
                f.Size = math.max(5, math.floor(size + 0.5))
                widget:SetFont(f)
            end
        end)
        return ok
    end

    local function SetFontBold(widget)
        if not IsValid(widget) then return false end
        local ok = pcall(function()
            if widget.Font then
                local f = widget.Font
                pcall(function() f.TypefaceFontName = "Bold" end)
                pcall(function() f.FontName = "Bold" end)
                widget:SetFont(f)
            end
        end)
        return ok
    end

    local function DestroyWidget(widget)
        if not widget then return end
        pcall(function() widget:RemoveFromParent() end)
        pcall(function() widget:ConditionalBeginDestroy() end)
    end

    -- Fresh match/session resolvers. Classic/TDM can replace the world, controller,
    -- pawn and HUD canvas while an old object still reports as valid for a short time.
    -- Never trust the cached controller/pawn as the first source during a transition.
    local function GetWorldSafe()
        local world=nil
        pcall(function()
            if slua and slua.getWorld then world=slua.getWorld() end
        end)
        return world
    end

    local function ResolveControllerFresh()
        local pc=nil
        pcall(function()
            if GameplayData and GameplayData.GetPlayerController then
                pc=GameplayData.GetPlayerController()
            end
        end)
        if not IsValid(pc) then
            pcall(function()
                if slua_GameFrontendHUD and slua_GameFrontendHUD.GetPlayerController then
                    pc=slua_GameFrontendHUD:GetPlayerController()
                end
            end)
        end
        return IsValid(pc) and pc or nil
    end

    local function GetController()
        local fresh=ResolveControllerFresh()
        if IsValid(fresh) then
            if ClearVisionV2.Controller~=fresh then
                ClearVisionV2.Controller=fresh
                ClearVisionV2.LocalPawn=nil
            end
            return fresh
        end
        local cached=ClearVisionV2.Controller
        return IsValid(cached) and cached or nil
    end

    local function ResolveLocalPawnFresh(pc)
        local pawn=nil

        -- BR/TDM source uses GetPlayerCharacter in several match systems; prefer it
        -- when available, then fall back through the other runtime accessors.
        pcall(function()
            if GameplayData and GameplayData.GetPlayerCharacter then
                pawn=GameplayData.GetPlayerCharacter()
            end
        end)
        if not IsValid(pawn) then
            pcall(function()
                if GameplayData and GameplayData.GetLocalCharacter then
                    pawn=GameplayData.GetLocalCharacter()
                end
            end)
        end
        if not IsValid(pawn) and IsValid(pc) then
            pcall(function()
                if pc.GetPlayerCharacterSafety then pawn=pc:GetPlayerCharacterSafety() end
            end)
        end
        if not IsValid(pawn) and IsValid(pc) then
            pcall(function()
                if pc.GetPawn then pawn=pc:GetPawn() end
            end)
        end
        return IsValid(pawn) and pawn or nil
    end

    local function GetLocalPawn(pc)
        local fresh=ResolveLocalPawnFresh(pc)
        if IsValid(fresh) then
            ClearVisionV2.LocalPawn=fresh
            return fresh
        end
        local cached=ClearVisionV2.LocalPawn
        return IsValid(cached) and cached or nil
    end

    local function GetActorLocation(actor)
        if not IsValid(actor) then return nil end
        local loc = nil
        pcall(function()
            if actor.K2_GetActorLocation then loc = actor:K2_GetActorLocation()
            elseif actor.GetActorLocation then loc = actor:GetActorLocation() end
        end)
        if not loc then
            pcall(function()
                if Game and Game.GetActorLocation then loc = Game:GetActorLocation(actor) end
            end)
        end
        return loc
    end

    local function DistanceMeters(a, b)
        if not a or not b then return math.huge end
        local dx = (a.X or 0) - (b.X or 0)
        local dy = (a.Y or 0) - (b.Y or 0)
        local dz = (a.Z or 0) - (b.Z or 0)
        return math.sqrt(dx*dx + dy*dy + dz*dz) / 100.0
    end

    local function GetPlayerState(character)
        if not IsValid(character) then return nil end
        local ps = nil
        pcall(function()
            if character.GetPlayerStateSafety then ps = character:GetPlayerStateSafety() end
        end)
        if not IsValid(ps) then pcall(function()
            if character.GetPlayerState then ps = character:GetPlayerState() end
        end) end
        if not IsValid(ps) then pcall(function() ps = character.PlayerState end) end
        return IsValid(ps) and ps or nil
    end

    local function GetTeamID(character)
        if not IsValid(character) then return nil end
        local team = nil
        pcall(function()
            if character.GetTeamID then team = character:GetTeamID() end
        end)
        if team == nil then
            local ps = GetPlayerState(character)
            if ps then
                pcall(function() if ps.GetTeamID then team = ps:GetTeamID() end end)
                if team == nil then pcall(function() team = ps.TeamID end) end
            end
        end
        if team == nil then pcall(function() team = character.TeamID end) end
        return team
    end

    local function IsAlive(character)
        if not IsValid(character) then return false end

        local ok, alive = pcall(function()
            if type(character.IsAlive) == "function" then return character:IsAlive() end
        end)
        if ok and type(alive) == "boolean" then return alive end

        local hp = nil
        pcall(function()
            if character.Health ~= nil then hp = character.Health
            elseif character.HP ~= nil then hp = character.HP
            elseif character.GetHealth then hp = character:GetHealth() end
        end)
        hp = tonumber(hp)
        return hp ~= nil and hp == hp and hp > 0
    end

    local function GetHealthPercent(character)
        local hp, maxHp = nil, nil
        pcall(function()
            if character.Health ~= nil then hp = character.Health
            elseif character.HP ~= nil then hp = character.HP
            elseif character.GetHealth then hp = character:GetHealth() end

            if character.MaxHealth ~= nil then maxHp = character.MaxHealth
            elseif character.HealthMax ~= nil then maxHp = character.HealthMax
            elseif character.MaxHP ~= nil then maxHp = character.MaxHP
            elseif character.GetHealthMax then maxHp = character:GetHealthMax()
            elseif character.GetMaxHealth then maxHp = character:GetMaxHealth() end
        end)

        hp = tonumber(hp) or 0
        maxHp = tonumber(maxHp) or 100
        if maxHp <= 0 then maxHp = 100 end
        local pct = hp / maxHp
        if pct < 0 then pct = 0 end
        if pct > 1 then pct = 1 end
        return pct
    end

    local function GetPlayerKey(character)
        local key = nil
        pcall(function()
            if character.GetPlayerKey then key = character:GetPlayerKey() end
        end)
        if key == nil then pcall(function() key = character.PlayerKey end) end
        if key == nil then
            local ps = GetPlayerState(character)
            if ps then pcall(function() key = ps.PlayerKey end) end
        end
        return key
    end

    local function Clamp(v, lo, hi)
        if v < lo then return lo end
        if v > hi then return hi end
        return v
    end

    -- Resolve the actual in-game player name. No fixed Clear Vision/Target Vision text.
    local function GetPlayerName(character)
        if not IsValid(character) then return "ENEMY", false end
        local name = nil
        local function accept(value)
            if value == nil or value == false then return end
            local ok, txt = pcall(tostring, value)
            if ok and txt ~= "" and txt ~= "nil" and txt ~= "None" then name = txt end
        end

        pcall(function()
            if type(character.GetPlayerNameSafety) == "function" then accept(character:GetPlayerNameSafety()) end
        end)
        if not name then
            pcall(function()
                if type(character.GetPlayerName) == "function" then accept(character:GetPlayerName()) end
            end)
        end

        if not name then
            local ps = GetPlayerState(character)
            if ps then
                pcall(function()
                    if type(ps.GetPlayerName) == "function" then accept(ps:GetPlayerName()) end
                end)
                if not name then pcall(function() accept(ps.PlayerName) end) end
                if not name then pcall(function() accept(ps.PlayerNamePrivate) end) end
            end
        end

        if name then return name, true end
        return "ENEMY", false
    end

    -- Bot classification follows the same runtime signals used by the supplied example.
    local function IsAI(character)
        if not IsValid(character) then return false end
        local isAI, hasSignal = false, false
        local function accept(v)
            if v == true or v == 1 then isAI, hasSignal = true, true
            elseif v == false or v == 0 then hasSignal = true end
        end
        local function field(obj, k)
            if not obj then return end
            pcall(function() accept(obj[k]) end)
        end
        local function method(obj, k)
            if not obj then return end
            pcall(function()
                local fn = obj[k]
                if type(fn) == "function" then accept(fn(obj)) end
            end)
        end

        pcall(function() if Game and Game.IsAI then accept(Game:IsAI(character)) end end)
        if not isAI then field(character, "bIsAI") end
        if not isAI then field(character, "IsAI") end
        if not isAI then method(character, "IsBot") end

        if not isAI then
            local ps = GetPlayerState(character)
            if ps then
                field(ps, "bIsABot")
                if not isAI then field(ps, "bIsBot") end
                if not isAI then field(ps, "bIsAI") end
                if not isAI then method(ps, "IsBot") end
            end
        end
        return isAI == true
    end

    local function GetViewportSize(pc)
        local w, h = 0, 0
        pcall(function()
            if pc and pc.GetViewportSize then
                local v = V2(0,0)
                pc:GetViewportSize(v)
                if v and type(v.X)=="number" and type(v.Y)=="number" then w,h=v.X,v.Y end
            end
        end)
        if w <= 200 then
            pcall(function()
                if WidgetLayoutLibrary and WidgetLayoutLibrary.GetViewportSize then
                    local v=WidgetLayoutLibrary.GetViewportSize(pc)
                    if v and type(v.X)=="number" and type(v.Y)=="number" then w,h=v.X,v.Y end
                end
            end)
        end
        if w <= 200 then w,h=ClearVisionV2._CachedViewportW or 1920,ClearVisionV2._CachedViewportH or 1080 end
        ClearVisionV2._CachedViewportW,ClearVisionV2._CachedViewportH=w,h
        return w,h
    end

    local function GetCharacterBounds(character)
        if not IsValid(character) then return nil, nil end
        local center, halfHeight = nil, nil

        local capsule = ClearVisionV2._CapsuleCache[character]
        if not IsValid(capsule) then
            capsule = nil
            pcall(function()
                if character.GetCapsuleComponent then capsule = character:GetCapsuleComponent()
                elseif character.CapsuleComponent then capsule = character.CapsuleComponent end
            end)
            if IsValid(capsule) then ClearVisionV2._CapsuleCache[character] = capsule end
        end

        if IsValid(capsule) then
            pcall(function()
                if capsule.K2_GetComponentLocation then center = capsule:K2_GetComponentLocation()
                elseif capsule.GetComponentLocation then center = capsule:GetComponentLocation() end

                if capsule.GetScaledCapsuleHalfHeight then halfHeight = capsule:GetScaledCapsuleHalfHeight()
                elseif capsule.GetUnscaledCapsuleHalfHeight then halfHeight = capsule:GetUnscaledCapsuleHalfHeight()
                elseif capsule.CapsuleHalfHeight then halfHeight = capsule.CapsuleHalfHeight end
            end)
        end

        if not center then center = GetActorLocation(character) end
        if not center then return nil, nil end

        if type(halfHeight) ~= "number" or halfHeight < 10 or halfHeight > 200 then
            halfHeight = 85
            pcall(function()
                if character.bIsCrouched then halfHeight = 60 end
                if character.IsProne and character:IsProne() then halfHeight = 25 end
            end)
        end

        local head = {X=center.X, Y=center.Y, Z=center.Z + halfHeight}
        local feet = {X=center.X, Y=center.Y, Z=center.Z - halfHeight}
        return head, feet
    end

    local function ResolveCanvasFresh()
        local tools=nil
        pcall(function() tools=require("GameLua.Mod.BaseMod.Common.UI.InGameUITools") end)
        if not tools then return nil end

        local ui=nil
        pcall(function()
            if tools.GetMainControlBaseUI then ui=tools.GetMainControlBaseUI() end
        end)
        if not IsValid(ui) then return nil end

        local canvas=nil
        pcall(function()
            if IsValid(ui.CanvasPanel_0) then canvas=ui.CanvasPanel_0 end
        end)
        if not IsValid(canvas) then
            pcall(function()
                if IsValid(ui.CanvasPanel_42) then canvas=ui.CanvasPanel_42 end
            end)
        end
        return IsValid(canvas) and canvas or nil
    end

    function ClearVisionV2.InitCanvas(forceRefresh)
        local old=ClearVisionV2.ESPCanvas
        if IsValid(old) and not forceRefresh then return true end

        local canvas=ResolveCanvasFresh()
        if not IsValid(canvas) then return IsValid(old) end

        -- Start()/session watchdog performs full cleanup before a cross-world canvas
        -- replacement. This local branch remains a defensive fallback for UI rebuilds.
        if canvas~=old then
            for key,data in pairs(ClearVisionV2.EnemyWidgets) do
                if data then
                    if data.Root then DestroyWidget(data.Root) end
                    if data.SnapLine and data.SnapLine.Widget then DestroyWidget(data.SnapLine.Widget) end
                    if data.DistanceText and data.DistanceText.Widget then DestroyWidget(data.DistanceText.Widget) end
                    if data.DistanceTextBack and data.DistanceTextBack.Widget then DestroyWidget(data.DistanceTextBack.Widget) end
                end
                ClearVisionV2.EnemyWidgets[key]=nil
            end
            if ClearVisionV2.Counter and ClearVisionV2.Counter.Root then DestroyWidget(ClearVisionV2.Counter.Root) end
            ClearVisionV2.Counter=nil
            ClearVisionV2._CounterVisible=nil
            ClearVisionV2._ProjectionCache={}
        end

        ClearVisionV2.ESPCanvas=canvas
        return true
    end

    function ClearVisionV2.UpdateCanvasTransform(pc)
        if not IsValid(ClearVisionV2.ESPCanvas) then return end
        local success = false

        pcall(function()
            local sbl = SlateBlueprintLibrary
            if sbl and sbl.AbsoluteToLocal then
                local geometry = ClearVisionV2.ESPCanvas:GetCachedGeometry()
                if geometry then
                    local p0 = sbl.AbsoluteToLocal(geometry, V2(0,0))
                    local p1 = sbl.AbsoluteToLocal(geometry, V2(100,100))
                    if p0 and p1 and type(p0.X)=="number" and type(p0.Y)=="number"
                        and type(p1.X)=="number" and type(p1.Y)=="number"
                        and p1.X ~= p0.X and p1.Y ~= p0.Y then
                        ClearVisionV2._CanvasScaleX = (p1.X-p0.X)/100.0
                        ClearVisionV2._CanvasScaleY = (p1.Y-p0.Y)/100.0
                        ClearVisionV2._CanvasOffsetX = p0.X
                        ClearVisionV2._CanvasOffsetY = p0.Y
                        success = true
                    end
                end
            end
        end)

        if not success then
            local scale = 1.0
            pcall(function()
                if WidgetLayoutLibrary and WidgetLayoutLibrary.GetViewportScale then
                    local candidate = WidgetLayoutLibrary.GetViewportScale(pc)
                    if type(candidate)=="number" and candidate > 0 then scale = candidate end
                end
            end)
            ClearVisionV2._CanvasScaleX = 1.0 / scale
            ClearVisionV2._CanvasScaleY = 1.0 / scale
            ClearVisionV2._CanvasOffsetX = 0
            ClearVisionV2._CanvasOffsetY = 0
        end
    end

    local function ScreenToCanvas(p)
        if not p then return nil end
        return {
            X = p.X * (ClearVisionV2._CanvasScaleX or 1.0) + (ClearVisionV2._CanvasOffsetX or 0.0),
            Y = p.Y * (ClearVisionV2._CanvasScaleY or 1.0) + (ClearVisionV2._CanvasOffsetY or 0.0)
        }
    end

    local function ProjectToCanvas(pc, worldLoc, cache)
        cache = cache or {}
        cache.Pix = cache.Pix or V2(0,0)
        local pix = cache.Pix
        pix.X, pix.Y = 0,0

        local okProjection = false
        pcall(function()
            local result = pc:ProjectWorldLocationToScreen(worldLoc, pix, true)
            okProjection = result == true or result == 1 or (pix.X ~= 0 or pix.Y ~= 0)
        end)
        if not okProjection then return false, nil end
        return true, ScreenToCanvas(pix)
    end

    local function NewWidget(path, outer)
        local obj = nil
        pcall(function() obj = CGame:NewObjectFromPath(path, outer) end)
        return IsValid(obj) and obj or nil
    end

    local function AddChild(parent, child, zOrder)
        if not IsValid(parent) or not IsValid(child) then return nil end
        local slot = nil
        pcall(function()
            slot = parent:AddChildToCanvas(child)
            if slot then
                slot:SetAutoSize(false)
                if zOrder then slot:SetZOrder(zOrder) end
            end
        end)
        return IsValid(slot) and slot or nil
    end

    local function CreateBorder(parent, color, z)
        local widget = NewWidget("/Script/UMG.Border", parent)
        if not widget then return nil end
        pcall(function()
            widget:SetBrushColor(color)
            widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
            widget:SetRenderTransformPivot(V2(0.0,0.5))
        end)
        local slot = AddChild(parent, widget, z or 1)
        if not slot then DestroyWidget(widget) return nil end
        return {Widget=widget, Slot=slot}
    end

    local function CreateText(parent, value, color, fontSize, z)
        local widget = NewWidget("/Script/UMG.TextBlock", parent)
        if not widget then return nil end
        pcall(function()
            widget:SetText(tostring(value or ""))
            widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
            if widget.SetJustification then widget:SetJustification(1) end
            if widget.SetAutoWrapText then widget:SetAutoWrapText(false) end
            if widget.SetClipping and UEnums and UEnums.EWidgetClipping and UEnums.EWidgetClipping.ClipToBounds then
                widget:SetClipping(UEnums.EWidgetClipping.ClipToBounds)
            end
        end)
        SetTextColor(widget, color or COLORS.White)
        SetFontSize(widget, fontSize or 12)

        local slot = AddChild(parent, widget, z or 5)
        if not slot then DestroyWidget(widget) return nil end
        return {Widget=widget, Slot=slot}
    end

    local function SetRect(item, x, y, w, h)
        if not item or not IsValid(item.Slot) then return false end
        local ok = pcall(function()
            item.Slot:SetPosition(V2(x,y))
            item.Slot:SetSize(V2(math.max(0.5,w), math.max(0.5,h)))
        end)
        return ok
    end

    local function SetLine(item, x1, y1, x2, y2, thickness)
        if not item or not IsValid(item.Widget) or not IsValid(item.Slot) then return false end
        local dx, dy = x2-x1, y2-y1
        local length = math.sqrt(dx*dx + dy*dy)
        if length < 0.2 then SetVisible(item.Widget, false) return false end

        local angle = ((math.atan2 and math.atan2(dy,dx)) or math.atan(dy,dx)) * 180.0 / math.pi
        local ok = pcall(function()
            item.Slot:SetPosition(V2(x1, y1-thickness*0.5))
            item.Slot:SetSize(V2(length, math.max(0.5,thickness)))
            item.Widget:SetRenderAngle(angle)
            item.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
        end)
        return ok
    end

    local function SetBorderColor(item, color)
        if item and IsValid(item.Widget) then
            pcall(function() item.Widget:SetBrushColor(color) end)
        end
    end

    local function SetTextValue(item, value)
        if item and IsValid(item.Widget) then
            pcall(function() item.Widget:SetText(tostring(value)) end)
        end
    end

    local function ApplyEnemyTheme(data, isAI)
        if not data then return end

        -- BOT = pale-pink border; REAL PLAYER = pale mint-green border.
        -- Both labels, names and distance text use red.
        local stroke      = isAI and COLORS.YellowBright or COLORS.BloodRedBright
        local innerStroke = isAI and COLORS.Yellow       or COLORS.BloodRed
        local dim         = isAI and COLORS.YellowDim    or COLORS.BloodRedDim
        local topGlow     = isAI and COLORS.YellowSoft   or COLORS.BloodRedSoft
        local bottomShade = isAI and COLORS.YellowShade  or COLORS.BloodRedShade
        local textColor   = COLORS.BotRedText

        for _,item in ipairs(data.Arc or {}) do SetBorderColor(item, stroke) end
        for _,item in ipairs(data.PlateLines or {}) do SetBorderColor(item, stroke) end
        for _,item in ipairs(data.StatusOuter or {}) do SetBorderColor(item, stroke) end
        for _,item in ipairs(data.PlateCornerFill or {}) do SetBorderColor(item, dim) end

        if data.PlateBGCore then SetBorderColor(data.PlateBGCore, dim) end
        if data.PlateBGMid then SetBorderColor(data.PlateBGMid, innerStroke) end
        if data.PlateTopGlow then SetBorderColor(data.PlateTopGlow, topGlow) end
        if data.PlateBottomShade then SetBorderColor(data.PlateBottomShade, bottomShade) end

        if data.SnapLine then SetBorderColor(data.SnapLine, stroke) end
        if data.TitleText then SetTextColor(data.TitleText.Widget, textColor) end
        if data.DistanceText then SetTextColor(data.DistanceText.Widget, textColor) end
        if data.DistanceTextBack then SetTextColor(data.DistanceTextBack.Widget, textColor) end

        data.LastThemeAI = isAI == true
    end

    local function ApplyV2FeatureVisibility(data)
        if not data then return end

        local showBracket = CV2Flag("EspV2Bracket", true)
        local showName = CV2Flag("EspV2Name", true)
        local showHealth = CV2Flag("EspV2Health", true)

        -- Visibility is a state change, not a frame update. Avoid dozens of UMG
        -- SetWidgetVisibility calls per enemy on every 0.033s draw tick.
        if data._VisBracket ~= showBracket then
            data._VisBracket = showBracket
            for _,item in ipairs(data.Arc or {}) do
                if item and item.Widget then SetVisible(item.Widget, showBracket) end
            end
        end

        if data._VisName ~= showName then
            data._VisName = showName
            local nameItems = {
                data.PlateBGCore, data.PlateBGMid, data.PlateTopGlow, data.PlateBottomShade,
                data.TitleText
            }
            for _,item in ipairs(nameItems) do
                if item and item.Widget then SetVisible(item.Widget, showName) end
            end
            for _,item in ipairs(data.PlateLines or {}) do
                if item and item.Widget then SetVisible(item.Widget, showName) end
            end
            for _,item in ipairs(data.PlateCornerFill or {}) do
                if item and item.Widget then SetVisible(item.Widget, showName) end
            end
        end

        if data._VisHealth ~= showHealth then
            data._VisHealth = showHealth
            for _,item in ipairs(data.StatusOuter or {}) do
                if item and item.Widget then SetVisible(item.Widget, showHealth) end
            end
            for _,item in ipairs(data.StatusInner or {}) do
                if item and item.Widget then SetVisible(item.Widget, showHealth) end
            end
        end
    end

    local function SetRootVisible(data, visible)
        if not data or not data.Root or data._RootVisible == visible then return end
        data._RootVisible = visible
        SetVisible(data.Root, visible)
    end

    local function SetSnapVisible(data, visible)
        if not data or not data.SnapLine or not data.SnapLine.Widget or data._SnapVisible == visible then return end
        data._SnapVisible = visible
        SetVisible(data.SnapLine.Widget, visible)
    end

    local function SetDistanceVisible(data, visible)
        if not data or data._DistanceVisible == visible then return end
        data._DistanceVisible = visible
        if data.DistanceText and data.DistanceText.Widget then SetVisible(data.DistanceText.Widget, visible) end
        if data.DistanceTextBack and data.DistanceTextBack.Widget then SetVisible(data.DistanceTextBack.Widget, visible) end
    end

    local function CreateEnemyWidget(key)
        if not ClearVisionV2.InitCanvas(false) then return nil end
        local parent = ClearVisionV2.ESPCanvas
        if not IsValid(parent) then return nil end

        local root = NewWidget("/Script/UMG.CanvasPanel", parent)
        if not root then return nil end
        local rootSlot = AddChild(parent, root, 20)
        if not rootSlot then DestroyWidget(root) return nil end

        local data = {
            Root=root,
            RootSlot=rootSlot,
            Arc={},
            PlateLines={},
            PlateCornerFill={},
            StatusOuter={},
            StatusInner={},
            Key=key,
            LastScale=nil,
            LastX=nil,
            LastY=nil,
            LastDistance=nil,
            LastHealth=nil,
            LastName=nil,
            LastThemeAI=nil,
            LastDistanceFont=nil,
            LastDistanceRenderedText=nil,
            LastDistanceAppliedFont=nil,
            _RootVisible=nil,
            _SnapVisible=nil,
            _DistanceVisible=nil,
            _VisBracket=nil,
            _VisName=nil,
            _VisHealth=nil,
        }

        -- The name plate fill is split into two contained rectangles. Their union
        -- stays entirely inside the 8-edge chamfered outline and cannot leak outside it.
        data.PlateBGCore = CreateBorder(root, COLORS.Dark2, 4)
        data.PlateBGMid = CreateBorder(root, COLORS.Dark2, 4)
        data.PlateTopGlow = CreateBorder(root, COLORS.GoldSoft, 5)
        data.PlateBottomShade = CreateBorder(root, Color(0.05,0.025,0.0,0.50), 5)
        data.TitleText = CreateText(root, "", COLORS.White, 22, 7)

        -- Distance lives directly on the game canvas. It has no background.
        data.DistanceTextBack = CreateText(parent, "", COLORS.Gold, 20, 58)
        data.DistanceText = CreateText(parent, "", COLORS.Gold, 20, 59)
        SetFontBold(data.DistanceTextBack and data.DistanceTextBack.Widget)
        SetFontBold(data.DistanceText and data.DistanceText.Widget)

        for i=1,8 do data.PlateLines[i] = CreateBorder(root, COLORS.Gold, 6) end
        for i=1,4 do data.PlateCornerFill[i] = CreateBorder(root, COLORS.GoldDim, 4) end
        for i=1,4 do
            data.StatusOuter[i] = CreateBorder(root, COLORS.Gold, 6)
            data.StatusInner[i] = CreateBorder(root, COLORS.Gray, 7)
        end

        -- 14 tapered main-arc segments + 4 mini brackets x 2 segments each.
        for i=1,22 do data.Arc[i] = CreateBorder(root, COLORS.Gold, 2) end

        -- Top-origin ESP line.
        data.SnapLine = CreateBorder(parent, COLORS.Gold, 1)

        if not data.PlateBGCore or not data.PlateBGMid or not data.PlateTopGlow or not data.PlateBottomShade or not data.TitleText or
           not data.DistanceText or not data.DistanceTextBack or not data.SnapLine then
            if data.SnapLine and data.SnapLine.Widget then DestroyWidget(data.SnapLine.Widget) end
            if data.DistanceText and data.DistanceText.Widget then DestroyWidget(data.DistanceText.Widget) end
            if data.DistanceTextBack and data.DistanceTextBack.Widget then DestroyWidget(data.DistanceTextBack.Widget) end
            DestroyWidget(root)
            return nil
        end

        ClearVisionV2.EnemyWidgets[key] = data
        return data
    end

    local function LayoutEnemy(data, s, displayName)
        if not data then return end
        local function X(v) return v*s end
        local function Y(v) return v*s end

        pcall(function() data.RootSlot:SetSize(V2(REF_W*s, REF_H*s)) end)

        -- Main bracket. The lower endpoint is aligned to REF_BODY_BOTTOM, so the
        -- visual bracket begins/ends on the same horizontal level as the enemy soles.
        local arcIndex = 1
        local cx, cy = 343, 550
        local rx, ry = 195.5, 356.0
        local function drawTaperedArc(a0, a1, segments)
            local px,py=nil,nil
            for i=0,segments do
                local t=i/segments
                local a=a0+(a1-a0)*t
                local xx=cx+math.cos(a)*rx
                local yy=cy+math.sin(a)*ry
                if px then
                    local mid=(i-0.5)/segments
                    local bell=math.sin(math.pi*mid)
                    if bell<0 then bell=0 end
                    local thin=Clamp(2.4*s,1.0,1.8)
                    local thick=Clamp(12.5*s,3.0,6.0)
                    local thickness=thin+(thick-thin)*(bell^1.45)
                    SetLine(data.Arc[arcIndex],X(px),Y(py),X(xx),Y(yy),thickness)
                    arcIndex=arcIndex+1
                end
                px,py=xx,yy
            end
        end
        drawTaperedArc(math.pi*0.56,math.pi*1.44,7)
        drawTaperedArc(-math.pi*0.44,math.pi*0.44,7)

        -- Four small brackets: two per side, placed INSIDE the main bracket and
        -- sampled from a smaller parallel ellipse so they stay parallel to it.
        local innerRX,innerRY=166.0,296.0
        local function miniBracket(centerA, slot)
            local d=math.pi*0.030
            local p={}
            for j=-1,1 do
                local a=centerA+j*d
                p[#p+1]={cx+math.cos(a)*innerRX,cy+math.sin(a)*innerRY}
            end
            local t=Clamp(7.0*s,1.6,3.8)
            SetLine(data.Arc[slot],X(p[1][1]),Y(p[1][2]),X(p[2][1]),Y(p[2][2]),t)
            SetLine(data.Arc[slot+1],X(p[2][1]),Y(p[2][2]),X(p[3][1]),Y(p[3][2]),t)
        end
        miniBracket(math.pi*0.84,15)
        miniBracket(math.pi*1.16,17)
        miniBracket(-math.pi*0.16,19)
        miniBracket(math.pi*0.16,21)

        -- Name + health are always above the head. Minimum pixel sizes keep them
        -- readable at long range without moving down onto the player body.
        displayName=tostring(displayName or "ENEMY")
        local nameLen=#displayName
        pcall(function() if utf8 and utf8.len then nameLen=utf8.len(displayName) or nameLen end end)
        if nameLen < 1 then nameLen=1 end

        local maxPlateW=420.0
        local minPlateW=118.0
        local padding=24.0
        local nameFont=Clamp(58*s,13,44)
        local estimated=nameLen*nameFont*0.60
        if estimated+padding>maxPlateW then
            nameFont=math.max(9.0,(maxPlateW-padding)/(nameLen*0.60))
            estimated=nameLen*nameFont*0.60
        end
        local plateW=Clamp(estimated+padding,minPlateW,maxPlateW)
        local plateH=Clamp(nameFont*1.50,28,64)

        local q=Clamp(28*s,7,21)
        local gap=Clamp(8*s,3,8)
        local statusW=q*4+gap*3
        local headLocalY=REF_BODY_TOP*s
        local bodyGap=Clamp(18*s,8,18)
        local statusGap=Clamp(7*s,3,8)
        local statusY=headLocalY-bodyGap-q
        local plateY=statusY-statusGap-plateH
        local plateCX=X(343)
        local plateX=plateCX-plateW*0.5

        -- True chamfered rectangle / elongated octagon: 8 distinct edges.
        local cut=Clamp(plateH*0.24,6,16)
        local pts={
            {plateX+cut,plateY},
            {plateX+plateW-cut,plateY},
            {plateX+plateW,plateY+cut},
            {plateX+plateW,plateY+plateH-cut},
            {plateX+plateW-cut,plateY+plateH},
            {plateX+cut,plateY+plateH},
            {plateX,plateY+plateH-cut},
            {plateX,plateY+cut},
        }

        -- Contained background: no rectangle extends beyond the octagon.
        SetRect(data.PlateBGCore,plateX+cut,plateY,math.max(1,plateW-cut*2),plateH)
        SetRect(data.PlateBGMid,plateX,plateY+cut,plateW,math.max(1,plateH-cut*2))
        local bandInset=math.max(2.0,cut*0.60)
        local bandW=math.max(1,plateW-bandInset*2)
        local bandH=math.max(1,plateH*0.18)
        SetRect(data.PlateTopGlow,plateX+bandInset,plateY+plateH*0.12,bandW,bandH)
        SetRect(data.PlateBottomShade,plateX+bandInset,plateY+plateH*0.70,bandW,bandH)

        -- Fill the four beveled corner wedges so no background gaps remain.
        local fillT=math.max(1.0,cut*1.22)
        SetLine(data.PlateCornerFill[1],plateX,plateY+cut,plateX+cut,plateY,fillT)
        SetLine(data.PlateCornerFill[2],plateX+plateW-cut,plateY,plateX+plateW,plateY+cut,fillT)
        SetLine(data.PlateCornerFill[3],plateX+plateW,plateY+plateH-cut,plateX+plateW-cut,plateY+plateH,fillT)
        SetLine(data.PlateCornerFill[4],plateX+cut,plateY+plateH,plateX,plateY+plateH-cut,fillT)

        local textPad=math.max(6.0,cut*0.60)
        SetRect(data.TitleText,plateX+textPad,plateY+2,plateW-textPad*2,plateH-4)
        SetFontSize(data.TitleText.Widget,nameFont)

        for i=1,8 do
            local a=pts[i]
            local b=pts[(i%8)+1]
            SetLine(data.PlateLines[i],a[1],a[2],b[1],b[2],Clamp(3.1*s,1.2,2.8))
        end

        local statusX=plateCX-statusW*0.5
        for i=1,4 do
            local bx=statusX+(i-1)*(q+gap)
            SetRect(data.StatusOuter[i],bx,statusY,q,q)
            local inset=math.max(2,q*0.14)
            SetRect(data.StatusInner[i],bx+inset,statusY+inset,q-inset*2,q-inset*2)
        end

        data.LastScale=s

        -- Geometry rebuilds call SetLine(), which makes line widgets visible.
        -- Mark feature visibility as dirty so OFF toggles are re-applied on
        -- this same draw tick. This fixes PLAYER NAME leaving its box/border
        -- visible after the text itself was switched off, and also hardens
        -- BRACKET / HEALTH visibility against future layout refreshes.
        data._VisName=nil
        data._VisBracket=nil
        data._VisHealth=nil
    end

    local function UpdateHealthSegments(data, pct, isAI)
        if not data then return end
        local themeColor=isAI and COLORS.YellowBright or COLORS.BloodRedBright
        local progress=math.max(0,math.min(1,pct or 0))*4.0
        for i=1,4 do
            local c
            if progress>=i then c=themeColor
            elseif progress>(i-1) then c=COLORS.White
            else c=COLORS.Gray end
            SetBorderColor(data.StatusInner[i],c)
        end
    end


    function ClearVisionV2.RemoveEnemy(key)
        local data = ClearVisionV2.EnemyWidgets[key]
        if data then
            if data.Root then DestroyWidget(data.Root) end
            if data.SnapLine and data.SnapLine.Widget then DestroyWidget(data.SnapLine.Widget) end
            if data.DistanceText and data.DistanceText.Widget then DestroyWidget(data.DistanceText.Widget) end
            if data.DistanceTextBack and data.DistanceTextBack.Widget then DestroyWidget(data.DistanceTextBack.Widget) end
        end
        ClearVisionV2.EnemyWidgets[key]=nil
        ClearVisionV2.EnemyCache[key]=nil
        ClearVisionV2.EnemyMeta[key]=nil
        ClearVisionV2._ProjectionCache[key]=nil
    end

    local function CreateCounterOverlay()
        if ClearVisionV2.Counter and IsValid(ClearVisionV2.Counter.Root) then return ClearVisionV2.Counter end
        if not ClearVisionV2.InitCanvas(false) then return nil end
        local parent=ClearVisionV2.ESPCanvas
        if not IsValid(parent) then return nil end

        local root=NewWidget("/Script/UMG.CanvasPanel",parent)
        if not root then return nil end
        local slot=AddChild(parent,root,60)
        if not slot then DestroyWidget(root) return nil end

        local c={
            Root=root,Slot=slot,
            LeftOuter={},RightOuter={},LeftInner={},RightInner={},LeftCornerFill={},RightCornerFill={},Diamond={},DiamondInner={},
            Crown={},Helmet={},
        }

        -- Contained backgrounds for each chamfered half; no rectangular fill can
        -- extend outside the outline.
        c.LeftCore=CreateBorder(root,COLORS.BloodRedDim,0)
        c.LeftMid=CreateBorder(root,COLORS.BloodRed,0)
        c.RightCore=CreateBorder(root,COLORS.YellowDim,0)
        c.RightMid=CreateBorder(root,COLORS.Yellow,0)

        -- Low-alpha highlight bands create a gradient-like metallic depth while
        -- staying within the safe central region of the chamfered panels.
        c.LeftTopGlow=CreateBorder(root,COLORS.BloodRedSoft,1)
        c.LeftBottomShade=CreateBorder(root,COLORS.BloodRedShade,1)
        c.RightTopGlow=CreateBorder(root,COLORS.YellowSoft,1)
        c.RightBottomShade=CreateBorder(root,COLORS.YellowShade,1)

        -- Center red/green diamond uses layered fills for a pseudo-3D gradient look.
        c.CenterRedCore=CreateBorder(root,COLORS.RedDim,1)
        c.CenterRedGlow=CreateBorder(root,COLORS.RedSoft,2)
        c.CenterGreenCore=CreateBorder(root,COLORS.GreenDim,3)
        c.CenterGreenGlow=CreateBorder(root,COLORS.GreenSoft,4)

        c.PlayerText=CreateText(root,"PLAYER: 0",COLORS.VividRed,20,8)
        c.BotText=CreateText(root,"BOT: 0",COLORS.VividRed,20,8)

        for i=1,8 do c.LeftOuter[i]=CreateBorder(root,COLORS.BloodRedBright,4) end
        for i=1,8 do c.RightOuter[i]=CreateBorder(root,COLORS.YellowBright,4) end
        for i=1,8 do c.LeftInner[i]=CreateBorder(root,COLORS.BloodRed,3) end
        for i=1,8 do c.RightInner[i]=CreateBorder(root,COLORS.Yellow,3) end
        for i=1,4 do c.LeftCornerFill[i]=CreateBorder(root,COLORS.BloodRedDim,1) end
        for i=1,4 do c.RightCornerFill[i]=CreateBorder(root,COLORS.YellowDim,1) end
        for i=1,4 do c.Diamond[i]=CreateBorder(root,COLORS.RedBright,6) end
        for i=1,4 do c.DiamondInner[i]=CreateBorder(root,COLORS.GreenBright,7) end

        -- Crown and helmet are line-art logos so they do not depend on font glyphs.
        for i=1,7 do c.Crown[i]=CreateBorder(root,COLORS.VividRed,7) end
        for i=1,9 do c.Helmet[i]=CreateBorder(root,COLORS.VividRed,7) end
        c.LeftDivider=CreateBorder(root,COLORS.BloodRedBright,5)
        c.RightDivider=CreateBorder(root,COLORS.YellowBright,5)
        c.StarH=CreateBorder(root,COLORS.GoldBright,7)
        c.StarV=CreateBorder(root,COLORS.GoldBright,7)

        if not c.LeftCore or not c.LeftMid or not c.RightCore or not c.RightMid or
           not c.CenterRedCore or not c.CenterGreenCore or
           not c.PlayerText or not c.BotText or not c.StarH or not c.StarV then
            DestroyWidget(root)
            return nil
        end
        ClearVisionV2.Counter=c
        return c
    end

    local function UpdateCounterOverlay(pc)
        local c=CreateCounterOverlay()
        if not c then return end
        local viewW,viewH=GetViewportSize(pc)

        -- V4 is exactly 20% smaller than V3's 0.31 viewport-width target.
        local screenW=Clamp(viewW*0.248,208,420)
        local screenH=Clamp(screenW*0.105,24,42)
        local top=Clamp(viewH*0.026,10,30)
        local topLeft=ScreenToCanvas({X=(viewW-screenW)*0.5,Y=top})
        local bottomRight=ScreenToCanvas({X=(viewW+screenW)*0.5,Y=top+screenH})
        local w=bottomRight.X-topLeft.X
        local h=bottomRight.Y-topLeft.Y
        if w<=0 or h<=0 then return end

        pcall(function()
            c.Slot:SetPosition(V2(topLeft.X,topLeft.Y))
            c.Slot:SetSize(V2(w,h))
        end)

        local half=w*0.5
        local centerGap=Clamp(h*0.76,14,30)
        local leftX0,leftX1=0,half-centerGap*0.5
        local rightX0,rightX1=half+centerGap*0.5,w
        local bevel=Clamp(h*0.22,5,10)
        local thick=Clamp(h*0.045,1.0,2.2)

        local function octagon(x0,x1,y0,y1,b)
            return {
                {x0+b,y0},{x1-b,y0},{x1,y0+b},{x1,y1-b},
                {x1-b,y1},{x0+b,y1},{x0,y1-b},{x0,y0+b},
            }
        end
        local function drawLoop(lines,pts,t)
            for i=1,8 do
                local a,b=pts[i],pts[(i%8)+1]
                SetLine(lines[i],a[1],a[2],b[1],b[2],t)
            end
        end

        local leftPts=octagon(leftX0,leftX1,0,h,bevel)
        local rightPts=octagon(rightX0,rightX1,0,h,bevel)
        drawLoop(c.LeftOuter,leftPts,thick)
        drawLoop(c.RightOuter,rightPts,thick)

        local inset=Clamp(h*0.105,2.2,4.6)
        local leftInner=octagon(leftX0+inset,leftX1-inset,inset,h-inset,math.max(2,bevel-inset*0.35))
        local rightInner=octagon(rightX0+inset,rightX1-inset,inset,h-inset,math.max(2,bevel-inset*0.35))
        drawLoop(c.LeftInner,leftInner,math.max(0.8,thick*0.62))
        drawLoop(c.RightInner,rightInner,math.max(0.8,thick*0.62))

        -- Backgrounds are unions of two contained rectangles, exactly like the name plate.
        SetRect(c.LeftCore,leftX0+bevel,0,math.max(1,(leftX1-leftX0)-bevel*2),h)
        SetRect(c.LeftMid,leftX0,bevel,math.max(1,leftX1-leftX0),math.max(1,h-bevel*2))
        SetRect(c.RightCore,rightX0+bevel,0,math.max(1,(rightX1-rightX0)-bevel*2),h)
        SetRect(c.RightMid,rightX0,bevel,math.max(1,rightX1-rightX0),math.max(1,h-bevel*2))

        -- Fill the beveled corner wedges so there are no empty gaps in the panel backgrounds.
        local fillT=math.max(1.0,bevel*1.28)
        SetLine(c.LeftCornerFill[1],leftX0,bevel,leftX0+bevel,0,fillT)
        SetLine(c.LeftCornerFill[2],leftX1-bevel,0,leftX1,bevel,fillT)
        SetLine(c.LeftCornerFill[3],leftX1,h-bevel,leftX1-bevel,h,fillT)
        SetLine(c.LeftCornerFill[4],leftX0+bevel,h,leftX0,h-bevel,fillT)
        SetLine(c.RightCornerFill[1],rightX0,bevel,rightX0+bevel,0,fillT)
        SetLine(c.RightCornerFill[2],rightX1-bevel,0,rightX1,bevel,fillT)
        SetLine(c.RightCornerFill[3],rightX1,h-bevel,rightX1-bevel,h,fillT)
        SetLine(c.RightCornerFill[4],rightX0+bevel,h,rightX0,h-bevel,fillT)

        local glowXPad=bevel+inset
        local bandH=math.max(1,h*0.18)
        SetRect(c.LeftTopGlow,leftX0+glowXPad,h*0.10,math.max(1,(leftX1-leftX0)-glowXPad*2),bandH)
        SetRect(c.LeftBottomShade,leftX0+glowXPad,h*0.71,math.max(1,(leftX1-leftX0)-glowXPad*2),bandH)
        SetRect(c.RightTopGlow,rightX0+glowXPad,h*0.10,math.max(1,(rightX1-rightX0)-glowXPad*2),bandH)
        SetRect(c.RightBottomShade,rightX0+glowXPad,h*0.71,math.max(1,(rightX1-rightX0)-glowXPad*2),bandH)

        -- Center red outer quadrilateral + inner green quadrilateral with 3D-like layered fills.
        local cx,cy=half,h*0.5
        local diamondR=h*0.60
        local innerR=diamondR*0.58
        local d={{cx,cy-diamondR},{cx+diamondR,cy},{cx,cy+diamondR},{cx-diamondR,cy}}
        local di={{cx,cy-innerR},{cx+innerR,cy},{cx,cy+innerR},{cx-innerR,cy}}
        for i=1,4 do SetLine(c.Diamond[i],d[i][1],d[i][2],d[(i%4)+1][1],d[(i%4)+1][2],math.max(thick,1.1)) end
        for i=1,4 do SetLine(c.DiamondInner[i],di[i][1],di[i][2],di[(i%4)+1][1],di[(i%4)+1][2],math.max(thick*0.78,1.0)) end

        -- Constrained fills / highlights to fake a metallic 3D gradient inside the diamonds.
        SetRect(c.CenterRedCore,cx-diamondR*0.38,cy-diamondR*0.68,diamondR*0.76,diamondR*1.36)
        SetRect(c.CenterRedGlow,cx-diamondR*0.26,cy-diamondR*0.50,diamondR*0.52,diamondR*0.38)
        SetRect(c.CenterGreenCore,cx-innerR*0.34,cy-innerR*0.62,innerR*0.68,innerR*1.24)
        SetRect(c.CenterGreenGlow,cx-innerR*0.20,cy-innerR*0.40,innerR*0.40,innerR*0.28)


        SetBorderColor(c.CenterRedCore,COLORS.RedDim)
        SetBorderColor(c.CenterRedGlow,COLORS.RedSoft)
        SetBorderColor(c.CenterGreenCore,COLORS.GreenDim)
        SetBorderColor(c.CenterGreenGlow,COLORS.GreenSoft)
        SetLine(c.StarH,cx-h*0.10,cy,cx+h*0.10,cy,math.max(1.0,thick*0.80))
        SetLine(c.StarV,cx,cy-h*0.14,cx,cy+h*0.14,math.max(1.0,thick*0.80))
        if c.StarH then SetVisible(c.StarH.Widget,false) end
        if c.StarV then SetVisible(c.StarV.Widget,false) end

        -- Stylized crown logo on the player side.
        local lcx=leftX0+(leftX1-leftX0)*0.14
        local ly=cy
        local rw=h*0.23
        local rh=h*0.24
        local crownPts={
            {lcx-rw,ly+rh*0.55},{lcx-rw*0.72,ly-rh*0.55},{lcx-rw*0.18,ly+rh*0.02},
            {lcx,ly-rh*0.78},{lcx+rw*0.20,ly+rh*0.02},{lcx+rw*0.72,ly-rh*0.55},{lcx+rw,ly+rh*0.55}
        }
        for i=1,6 do SetLine(c.Crown[i],crownPts[i][1],crownPts[i][2],crownPts[i+1][1],crownPts[i+1][2],math.max(1,thick*1.05)) end
        SetLine(c.Crown[7],lcx-rw,ly+rh*0.70,lcx+rw,ly+rh*0.70,math.max(1,thick*1.05))

        -- Stylized helmet logo on the bot side.
        local rcx=rightX1-(rightX1-rightX0)*0.14
        local topY=ly-rh*0.75
        local botY=ly+rh*0.75
        local hw=rw*0.92
        local hp={
            {rcx-hw,ly-rh*0.40},{rcx-hw*0.62,topY},{rcx,topY-rh*0.10},{rcx+hw*0.62,topY},
            {rcx+hw,ly-rh*0.40},{rcx+hw*0.76,botY},{rcx+hw*0.18,ly+rh*0.28},
            {rcx,botY},{rcx-hw*0.18,ly+rh*0.28},{rcx-hw*0.76,botY}
        }
        for i=1,9 do SetLine(c.Helmet[i],hp[i][1],hp[i][2],hp[i+1][1],hp[i+1][2],math.max(1,thick*1.0)) end

        -- Vertical separators between logo and text.
        local leftDivX=leftX0+(leftX1-leftX0)*0.25
        local rightDivX=rightX1-(rightX1-rightX0)*0.25
        SetLine(c.LeftDivider,leftDivX,h*0.20,leftDivX,h*0.80,math.max(1,thick*0.85))
        SetLine(c.RightDivider,rightDivX,h*0.20,rightDivX,h*0.80,math.max(1,thick*0.85))

        local font=Clamp(h*0.42,10,19)
        SetRect(c.PlayerText,leftDivX+h*0.12,h*0.12,(leftX1-leftDivX)-h*0.20,h*0.76)
        SetRect(c.BotText,rightX0+h*0.12,h*0.12,(rightDivX-rightX0)-h*0.20,h*0.76)
        SetFontSize(c.PlayerText.Widget,font)
        SetFontSize(c.BotText.Widget,font)
        SetFontBold(c.PlayerText.Widget)
        SetFontBold(c.BotText.Widget)
        SetTextColor(c.PlayerText.Widget,COLORS.VividRed)
        SetTextColor(c.BotText.Widget,COLORS.VividRed)
        SetTextValue(c.PlayerText,"PLAYER: "..tostring(ClearVisionV2.RealEnemyCount or 0))
        SetTextValue(c.BotText,"BOT: "..tostring(ClearVisionV2.BotEnemyCount or 0))
    end

    local function AppendPawnCollection(out, seen, collection)
        if collection==nil then return end
        local addedByArray=false
        pcall(function()
            if type(collection.Num)=="function" and type(collection.Get)=="function" then
                local n=tonumber(collection:Num()) or 0
                for i=0,n-1 do
                    local pawn=collection:Get(i)
                    if IsValid(pawn) and not seen[pawn] then
                        seen[pawn]=true
                        out[#out+1]=pawn
                    end
                end
                addedByArray=true
            end
        end)
        if addedByArray then return end
        pcall(function()
            for _,pawn in pairs(collection) do
                if IsValid(pawn) and not seen[pawn] then
                    seen[pawn]=true
                    out[#out+1]=pawn
                end
            end
        end)
    end

    local function CollectPlayerPawns()
        local out,seen={},{}

        -- Engine snapshot: works in many BR/training builds.
        pcall(function()
            if Game and Game.GetAllPlayerPawns then
                AppendPawnCollection(out,seen,Game:GetAllPlayerPawns())
            end
        end)

        -- GameplayData snapshot: important fallback for Classic/TDM where the engine
        -- pawn list may be unavailable or incomplete during/after match transitions.
        pcall(function()
            if GameplayData and GameplayData.GetAllPlayerCharacters then
                AppendPawnCollection(out,seen,GameplayData.GetAllPlayerCharacters())
            end
        end)
        pcall(function()
            if GameplayData and GameplayData.GameCharacters then
                AppendPawnCollection(out,seen,GameplayData.GameCharacters)
            end
        end)

        return out
    end

    function ClearVisionV2.RefreshEnemies()
        if not ClearVisionV2.Active then return false end

        local pc = GetController()
        local me = GetLocalPawn(pc)
        if not IsValid(pc) or not IsValid(me) then return false end

        local myTeam = GetTeamID(me)
        local myLoc = GetActorLocation(me)
        if not myLoc then return false end

        local pawns=CollectPlayerPawns()
        if type(pawns)~="table" then return false end

        local candidates = {}
        local seen = {}

        pcall(function()
            for _,pawn in pairs(pawns) do
                if IsValid(pawn) and pawn ~= me and IsAlive(pawn) then
                    local team=GetTeamID(pawn)
                    local sameTeam=false
                    if myTeam~=nil and team~=nil then
                        local myNum,teamNum=tonumber(myTeam),tonumber(team)
                        -- Zero/negative IDs are commonly transitional/unknown values.
                        if myNum and teamNum then
                            sameTeam=(myNum>0 and teamNum>0 and myNum==teamNum)
                        else
                            sameTeam=(tostring(myTeam)~="" and tostring(team)~="" and tostring(team)==tostring(myTeam))
                        end
                    end
                    if not sameTeam then
                        local loc = GetActorLocation(pawn)
                        local d = DistanceMeters(myLoc,loc)
                        if d <= ClearVisionV2.RangeMeters then
                            local key = tostring(GetPlayerKey(pawn) or pawn)
                            if not seen[key] then
                                seen[key]=true
                                local name,resolved=GetPlayerName(pawn)
                                local bot=IsAI(pawn)
                                candidates[#candidates+1]={Key=key,Pawn=pawn,Distance=d,Name=name,NameResolved=resolved,IsAI=bot}
                            end
                        end
                    end
                end
            end
        end)

        table.sort(candidates,function(a,b) return a.Distance < b.Distance end)

        local selected, meta = {}, {}
        local realCount, botCount = 0,0
        local count = math.min(#candidates,ClearVisionV2.MaxEnemies)
        for i=1,count do
            local c=candidates[i]
            selected[c.Key]=c.Pawn
            meta[c.Key]={Name=c.Name,NameResolved=c.NameResolved,IsAI=c.IsAI}
            if c.IsAI then botCount=botCount+1 else realCount=realCount+1 end
        end

        local stale={}
        for key in pairs(ClearVisionV2.EnemyCache) do
            if selected[key]==nil or selected[key]~=ClearVisionV2.EnemyCache[key] then stale[#stale+1]=key end
        end
        for _,key in ipairs(stale) do ClearVisionV2.RemoveEnemy(key) end

        local countChanged=(ClearVisionV2.RealEnemyCount~=realCount) or (ClearVisionV2.BotEnemyCount~=botCount)
        ClearVisionV2.EnemyCache=selected
        ClearVisionV2.EnemyMeta=meta
        ClearVisionV2.RealEnemyCount=realCount
        ClearVisionV2.BotEnemyCount=botCount
        if CV2Flag("EspV2Counter", true) and (countChanged or not ClearVisionV2.Counter) then
            UpdateCounterOverlay(pc)
        end
        return true
    end

    local function GetCameraContext(pc)
        if not IsValid(pc) then return nil,nil end
        local camLoc,camYaw=nil,nil
        local mgr=nil
        pcall(function()
            if pc.GetPlayerCameraManager then mgr=pc:GetPlayerCameraManager() end
            if not IsValid(mgr) then mgr=pc.PlayerCameraManager end
        end)
        if IsValid(mgr) then
            pcall(function() if mgr.GetCameraLocation then camLoc=mgr:GetCameraLocation() end end)
            pcall(function()
                if mgr.GetCameraRotation then
                    local r=mgr:GetCameraRotation()
                    if r and r.Yaw~=nil then camYaw=math.rad(r.Yaw) end
                end
            end)
        end
        if camYaw==nil then
            pcall(function()
                if pc.GetControlRotation then
                    local r=pc:GetControlRotation()
                    if r and r.Yaw~=nil then camYaw=math.rad(r.Yaw) end
                end
            end)
        end
        if not camLoc then
            local pawn=GetLocalPawn(pc)
            camLoc=GetActorLocation(pawn)
        end
        return camLoc,camYaw
    end

    local function CanvasBounds(viewW,viewH)
        local a=ScreenToCanvas({X=0,Y=0})
        local b=ScreenToCanvas({X=viewW,Y=viewH})
        return math.min(a.X,b.X),math.max(a.X,b.X),math.min(a.Y,b.Y),math.max(a.Y,b.Y)
    end

    local function IsCanvasOnScreen(p,viewW,viewH,margin,bounds)
        if not p then return false end
        margin=margin or 2
        local minX,maxX,minY,maxY
        if bounds then
            minX,maxX,minY,maxY=bounds[1],bounds[2],bounds[3],bounds[4]
        else
            minX,maxX,minY,maxY=CanvasBounds(viewW,viewH)
        end
        return p.X>=minX+margin and p.X<=maxX-margin and p.Y>=minY+margin and p.Y<=maxY-margin
    end

    local function Get360Angle(pc,worldLoc,centerCanvas,camLoc,camYaw)
        if not worldLoc or not centerCanvas then return nil end
        local pix=V2(0,0)
        local projected=false
        pcall(function()
            local res=pc:ProjectWorldLocationToScreen(worldLoc,pix,true)
            projected=(res==true or res==1)
        end)
        if projected then
            local cp=ScreenToCanvas(pix)
            local dx,dy=cp.X-centerCanvas.X,cp.Y-centerCanvas.Y
            if math.abs(dx)>0.05 or math.abs(dy)>0.05 then
                return (math.atan2 and math.atan2(dy,dx)) or math.atan(dy,dx)
            end
        end
        if not camLoc or camYaw==nil then camLoc,camYaw=GetCameraContext(pc) end
        if not camLoc or camYaw==nil then return nil end
        local dx=(worldLoc.X or 0)-(camLoc.X or 0)
        local dy=(worldLoc.Y or 0)-(camLoc.Y or 0)
        local cy,sy=math.cos(camYaw),math.sin(camYaw)
        local forward=dx*cy+dy*sy
        local right=-dx*sy+dy*cy
        if math.abs(forward)<0.001 and math.abs(right)<0.001 then return nil end
        return (math.atan2 and math.atan2(-forward,right)) or math.atan(-forward,right)
    end

    local function GetEdgePosition(angle,centerCanvas,viewW,viewH,margin,bounds)
        if angle==nil then return nil end
        local minX,maxX,minY,maxY
        if bounds then
            minX,maxX,minY,maxY=bounds[1],bounds[2],bounds[3],bounds[4]
        else
            minX,maxX,minY,maxY=CanvasBounds(viewW,viewH)
        end
        margin=margin or 42
        local halfW=math.max(8,math.min(centerCanvas.X-minX,maxX-centerCanvas.X)-margin)
        local halfH=math.max(8,math.min(centerCanvas.Y-minY,maxY-centerCanvas.Y)-margin)
        local dx,dy=math.cos(angle),math.sin(angle)
        local ax,ay=math.abs(dx),math.abs(dy)
        local tx=ax>0.0001 and halfW/ax or 1e9
        local ty=ay>0.0001 and halfH/ay or 1e9
        local t=math.min(tx,ty)
        return {X=centerCanvas.X+dx*t,Y=centerCanvas.Y+dy*t}
    end

    local function PlaceDistanceText(data,text,font,x,y,color)
        if not data or not data.DistanceText or not data.DistanceTextBack then return end
        text=tostring(text or "--m")
        font=Clamp(font or 18,13,42)
        local width=Clamp(#text*font*0.72+12,46,180)
        local height=Clamp(font*1.35,24,58)
        local drawX=x-width*0.5
        local drawY=y-height*0.5

        -- Position must move every frame, but font/text/color are mostly static.
        SetRect(data.DistanceTextBack,drawX+1.0,drawY+1.0,width,height)
        SetRect(data.DistanceText,drawX,drawY,width,height)

        if not data.LastDistanceAppliedFont or math.abs(data.LastDistanceAppliedFont-font) > 0.49 then
            SetFontSize(data.DistanceTextBack.Widget,font)
            SetFontSize(data.DistanceText.Widget,font)
            data.LastDistanceAppliedFont=font
        end
        if data.LastDistanceRenderedText ~= text then
            SetTextValue(data.DistanceTextBack,text)
            SetTextValue(data.DistanceText,text)
            data.LastDistanceRenderedText=text
        end
        -- Theme changes already recolor distance text in ApplyEnemyTheme.
        SetDistanceVisible(data,true)
    end

    function ClearVisionV2.Update()
        if not CV2Flag("EspV2Enabled", false) then
            if ClearVisionV2.Active then ClearVisionV2.Stop() end
            return false
        end
        if not ClearVisionV2.Active then return false end
        if not ClearVisionV2.InitCanvas(false) then return false end

        local pc=GetController()
        local me=GetLocalPawn(pc)
        if not IsValid(pc) or not IsValid(me) then return false end

        ClearVisionV2._FrameSerial=(ClearVisionV2._FrameSerial or 0)+1
        local frameSerial=ClearVisionV2._FrameSerial

        -- Canvas transform and static counter geometry do not need a 30 FPS refresh.
        -- Throttling these UMG-heavy operations preserves smooth enemy movement.
        if frameSerial == 1 or (frameSerial % (ClearVisionV2._TransformEveryNFrames or 6)) == 0 then
            ClearVisionV2.UpdateCanvasTransform(pc)
        end
        if CV2Flag("EspV2Counter", true) then
            if not (ClearVisionV2.Counter and IsValid(ClearVisionV2.Counter.Root))
                or (frameSerial % (ClearVisionV2._CounterEveryNFrames or 6)) == 0 then
                UpdateCounterOverlay(pc)
            end
            if ClearVisionV2.Counter and ClearVisionV2.Counter.Root and ClearVisionV2._CounterVisible ~= true then
                SetVisible(ClearVisionV2.Counter.Root,true)
                ClearVisionV2._CounterVisible=true
            end
        elseif ClearVisionV2.Counter and ClearVisionV2.Counter.Root and ClearVisionV2._CounterVisible ~= false then
            SetVisible(ClearVisionV2.Counter.Root,false)
            ClearVisionV2._CounterVisible=false
        end
        local myLoc=GetActorLocation(me)
        if not myLoc then return false end

        local viewW,viewH=GetViewportSize(pc)
        local topOrigin=ScreenToCanvas({X=viewW*0.5,Y=0})
        local centerCanvas=ScreenToCanvas({X=viewW*0.5,Y=viewH*0.5})
        local frameBounds={CanvasBounds(viewW,viewH)}
        local camLoc,camYaw=GetCameraContext(pc)
        local camCos,camSin=nil,nil
        if camYaw~=nil then camCos,camSin=math.cos(camYaw),math.sin(camYaw) end

        for key,character in pairs(ClearVisionV2.EnemyCache) do
            if not IsValid(character) or not IsAlive(character) then
                ClearVisionV2.RemoveEnemy(key)
            else
                local headLoc,feetLoc=GetCharacterBounds(character)
                local worldLoc=nil
                if headLoc and feetLoc then
                    worldLoc={
                        X=((headLoc.X or 0)+(feetLoc.X or 0))*0.5,
                        Y=((headLoc.Y or 0)+(feetLoc.Y or 0))*0.5,
                        Z=((headLoc.Z or 0)+(feetLoc.Z or 0))*0.5,
                    }
                end
                local data=ClearVisionV2.EnemyWidgets[key]
                if not data then data=CreateEnemyWidget(key) end

                if data and headLoc and feetLoc and worldLoc then
                    local meta=ClearVisionV2.EnemyMeta[key] or {}
                    local isAI=meta.IsAI==true
                    if data.LastThemeAI~=isAI then ApplyEnemyTheme(data,isAI) end
                    local themeColor=isAI and COLORS.YellowBright or COLORS.BloodRedBright

                    local proj=ClearVisionV2._ProjectionCache[key]
                    if not proj then proj={Head={},Feet={}} ClearVisionV2._ProjectionCache[key]=proj end
                    local headOK,head=ProjectToCanvas(pc,headLoc,proj.Head)
                    local feetOK,feet=ProjectToCanvas(pc,feetLoc,proj.Feet)

                    local headInside=headOK and IsCanvasOnScreen(head,viewW,viewH,0,frameBounds)
                    local feetInside=feetOK and IsCanvasOnScreen(feet,viewW,viewH,0,frameBounds)
                    local bodyH=(headOK and feetOK and head and feet) and (feet.Y-head.Y) or nil
                    local inFront=true
                    if camLoc and camYaw~=nil and worldLoc then
                        local dx=(worldLoc.X or 0)-(camLoc.X or 0)
                        local dy=(worldLoc.Y or 0)-(camLoc.Y or 0)
                        inFront=(dx*(camCos or math.cos(camYaw))+dy*(camSin or math.sin(camYaw)))>0
                    end
                    local onScreen=inFront and headInside and feetInside and bodyH and bodyH>12 and bodyH<3000

                    local distance=DistanceMeters(myLoc,worldLoc)
                    local rounded=math.max(0,math.floor(distance+0.5))
                    if data and data.LastDistanceRounded ~= rounded then
                        data.LastDistanceRounded=rounded
                        data.LastDistanceText=tostring(rounded).."m"
                    end
                    local distText=(data and data.LastDistanceText) or (tostring(rounded).."m")

                    if onScreen then
                        -- Keep head/feet mapping exact; only the bracket geometry itself is 15% smaller.
                        local s=bodyH/REF_BODY_SPAN
                        local centerX=(head.X+feet.X)*0.5
                        local rootX=centerX-(REF_W*s*0.5)
                        local rootY=feet.Y-(REF_BODY_BOTTOM*s) -- exact foot/sole anchor

                        local name=meta.Name
                        if not name or name=="" then name=select(1,GetPlayerName(character)) end
                        name=tostring(name or "ENEMY")

                        if not data.LastScale or math.abs(data.LastScale-s)>0.003 or data.LastName~=name then
                            LayoutEnemy(data,s,name)
                            data.LastName=name
                            ApplyEnemyTheme(data,isAI)
                        end

                        if not data.LastX or math.abs(data.LastX-rootX)>0.2 or not data.LastY or math.abs(data.LastY-rootY)>0.2 then
                            pcall(function() data.RootSlot:SetPosition(V2(rootX,rootY)) end)
                            data.LastX,data.LastY=rootX,rootY
                        end

                        if data.LastRenderedName~=name then
                            SetTextValue(data.TitleText,name)
                            data.LastRenderedName=name
                        end

                        ApplyV2FeatureVisibility(data)

                        local health=GetHealthPercent(character)
                        if data.LastHealth==nil or math.abs(data.LastHealth-health)>0.01 or data.LastHealthAI~=isAI then
                            UpdateHealthSegments(data,health,isAI)
                            data.LastHealth=health
                            data.LastHealthAI=isAI
                        end

                        -- Top-origin snap line. Example Lua thickness=1.0; requested v3=1.5x.
                        if data.SnapLine and topOrigin and CV2Flag("EspV2SnapLine", true) then
                            SetLine(data.SnapLine,topOrigin.X,topOrigin.Y,head.X,head.Y,1.5)
                            SetSnapVisible(data,true)
                        elseif data.SnapLine then
                            SetSnapVisible(data,false)
                        end

                        -- Distance always sits below projected feet, independent of minimum font size.
                        local distFont=Clamp(60*s,13,42)
                        local distGap=Clamp(16*s,8,16)
                        local distanceTextColor=isAI and COLORS.BotRedText or COLORS.White
                        if CV2Flag("EspV2Distance", true) then
                            PlaceDistanceText(data,distText,distFont,feet.X,feet.Y+distGap+distFont*0.58,distanceTextColor)
                        else
                            SetDistanceVisible(data,false)
                        end
                        data.LastDistanceFont=distFont
                        SetRootVisible(data,true)
                    else
                        -- Off-screen: hide body-attached UI and top line, but keep a 360-degree
                        -- edge distance alert so targets behind/left/right still produce an on-screen cue.
                        SetRootVisible(data,false)
                        if data.SnapLine then SetSnapVisible(data,false) end
                        local angle=Get360Angle(pc,worldLoc,centerCanvas,camLoc,camYaw)
                        local edge=GetEdgePosition(angle,centerCanvas,viewW,viewH,48,frameBounds)
                        if edge and CV2Flag("EspV2Distance", true) and CV2Flag("EspV2Offscreen", true) then
                            local font=data.LastDistanceFont or 18
                            local distanceTextColor=isAI and COLORS.BotRedText or COLORS.White
                            PlaceDistanceText(data,distText,font,edge.X,edge.Y,distanceTextColor)
                        else
                            SetDistanceVisible(data,false)
                        end
                    end
                elseif data then
                    SetRootVisible(data,false)
                    if data.SnapLine then SetSnapVisible(data,false) end
                    SetDistanceVisible(data,false)
                end
            end
        end
        return true
    end

    function ClearVisionV2.RemoveTimers()
        -- Invalidate callbacks first; even if native RemoveGameTimer fails, stale
        -- closures immediately become no-ops.
        ClearVisionV2._TimerGeneration=(ClearVisionV2._TimerGeneration or 0)+1
        local owner = ClearVisionV2.TimerOwner
        if IsValid(owner) then
            if ClearVisionV2.ScanTimer then pcall(function() owner:RemoveGameTimer(ClearVisionV2.ScanTimer) end) end
            if ClearVisionV2.DrawTimer then pcall(function() owner:RemoveGameTimer(ClearVisionV2.DrawTimer) end) end
        end
        ClearVisionV2.ScanTimer=nil
        ClearVisionV2.DrawTimer=nil
        ClearVisionV2.TimerOwner=nil
    end

    function ClearVisionV2.Stop()
        ClearVisionV2.Active=false
        ClearVisionV2.RemoveTimers()
        for key,data in pairs(ClearVisionV2.EnemyWidgets) do
            if data then
                if data.Root then DestroyWidget(data.Root) end
                if data.SnapLine and data.SnapLine.Widget then DestroyWidget(data.SnapLine.Widget) end
                if data.DistanceText and data.DistanceText.Widget then DestroyWidget(data.DistanceText.Widget) end
                if data.DistanceTextBack and data.DistanceTextBack.Widget then DestroyWidget(data.DistanceTextBack.Widget) end
            end
            ClearVisionV2.EnemyWidgets[key]=nil
        end
        if ClearVisionV2.Counter and ClearVisionV2.Counter.Root then DestroyWidget(ClearVisionV2.Counter.Root) end
        ClearVisionV2.Counter=nil
        ClearVisionV2.EnemyCache={}
        ClearVisionV2.EnemyMeta={}
        ClearVisionV2._ProjectionCache={}
        ClearVisionV2.RealEnemyCount=0
        ClearVisionV2.BotEnemyCount=0
        ClearVisionV2._FrameSerial=0
        ClearVisionV2._CounterVisible=nil
        ClearVisionV2.Controller=nil
        ClearVisionV2.LocalPawn=nil
        ClearVisionV2.ESPCanvas=nil
        ClearVisionV2._SessionWorld=nil
        ClearVisionV2._SessionController=nil
        ClearVisionV2._SessionPawn=nil
        ClearVisionV2._SessionCanvas=nil

        local retryOwner=ClearVisionV2.StartRetryOwner
        local retryTimer=ClearVisionV2.StartRetryTimer
        ClearVisionV2.StartRetryOwner=nil
        ClearVisionV2.StartRetryTimer=nil
        if retryOwner and retryTimer and type(retryOwner.RemoveGameTimer)=="function" then
            pcall(function() retryOwner:RemoveGameTimer(retryTimer) end)
        end
        return true
    end

    function ClearVisionV2.Start()
        if not CV2Flag("EspV2Enabled", false) then return false end
        if ClearVisionV2.Active and ClearVisionV2.ScanTimer and ClearVisionV2.DrawTimer then return true end

        local pc=ResolveControllerFresh() or GetController()
        local me=ResolveLocalPawnFresh(pc) or GetLocalPawn(pc)
        if not IsValid(pc) or not IsValid(me) then return false end

        ClearVisionV2.Controller=pc
        ClearVisionV2.LocalPawn=me
        ClearVisionV2.ESPCanvas=nil
        if not ClearVisionV2.InitCanvas(true) then return false end
        if type(pc.AddGameTimer)~="function" then return false end

        ClearVisionV2.RemoveTimers()
        ClearVisionV2.Active=true
        ClearVisionV2.TimerOwner=pc
        ClearVisionV2._SessionWorld=GetWorldSafe()
        ClearVisionV2._SessionController=pc
        ClearVisionV2._SessionPawn=me
        ClearVisionV2._SessionCanvas=ClearVisionV2.ESPCanvas
        ClearVisionV2._FrameSerial=0
        ClearVisionV2._CounterVisible=nil
        ClearVisionV2._TimerGeneration=(ClearVisionV2._TimerGeneration or 0)+1
        local timerGeneration=ClearVisionV2._TimerGeneration

        pcall(ClearVisionV2.RefreshEnemies)
        pcall(ClearVisionV2.Update)

        local ok1,t1=pcall(function()
            return pc:AddGameTimer(ClearVisionV2.ScanInterval,true,function()
                if ClearVisionV2.Active and ClearVisionV2._TimerGeneration==timerGeneration then
                    pcall(ClearVisionV2.RefreshEnemies)
                end
            end)
        end)
        local ok2,t2=pcall(function()
            return pc:AddGameTimer(ClearVisionV2.DrawInterval,true,function()
                if ClearVisionV2.Active and ClearVisionV2._TimerGeneration==timerGeneration then
                    pcall(ClearVisionV2.Update)
                end
            end)
        end)

        if ok1 and t1 then ClearVisionV2.ScanTimer=t1 end
        if ok2 and t2 then ClearVisionV2.DrawTimer=t2 end

        if not ClearVisionV2.ScanTimer or not ClearVisionV2.DrawTimer then
            ClearVisionV2.Stop()
            return false
        end
        return true
    end

    function ClearVisionV2.ScheduleStart(owner)
        if not CV2Flag("EspV2Enabled", false) then return false end
        if ClearVisionV2.Active then return true end
        if ClearVisionV2.StartRetryTimer then return false end

        if ClearVisionV2.Start() then return true end

        if owner and type(owner.AddGameTimer)=="function" then
            ClearVisionV2.StartRetryOwner=owner
            local ok,timer=pcall(function()
                return owner:AddGameTimer(1.0,true,function()
                    if ClearVisionV2.Start() then
                        local o=ClearVisionV2.StartRetryOwner
                        local h=ClearVisionV2.StartRetryTimer
                        ClearVisionV2.StartRetryOwner=nil
                        ClearVisionV2.StartRetryTimer=nil
                        if o and h and type(o.RemoveGameTimer)=="function" then
                            pcall(function() o:RemoveGameTimer(h) end)
                        end
                    end
                end)
            end)
            if ok and timer then
                ClearVisionV2.StartRetryTimer=timer
                return false
            end
        end
        return false
    end

    function ClearVisionV2.SyncEnabled()
        if not CV2Flag("EspV2Enabled", false) then
            if ClearVisionV2.Active or ClearVisionV2.StartRetryTimer then
                ClearVisionV2.Stop()
            end
            return true
        end

        -- Match/session watchdog. Training -> Classic/TDM and respawns can replace
        -- the world/controller/pawn/canvas without immediately invalidating the old
        -- UObject. If any session identity changed, rebuild V2 on the new match.
        local currentWorld=GetWorldSafe()
        local currentPC=ResolveControllerFresh()
        local currentPawn=ResolveLocalPawnFresh(currentPC)
        local currentCanvas=ResolveCanvasFresh()

        if ClearVisionV2.Active then
            local stale=false
            if not IsValid(ClearVisionV2.TimerOwner) then stale=true end
            if IsValid(currentPC) and ClearVisionV2._SessionController~=currentPC then stale=true end
            if IsValid(currentPawn) and ClearVisionV2._SessionPawn~=currentPawn then stale=true end
            if IsValid(currentCanvas) and ClearVisionV2._SessionCanvas~=currentCanvas then stale=true end
            if currentWorld~=nil and ClearVisionV2._SessionWorld~=nil
                and currentWorld~=ClearVisionV2._SessionWorld then stale=true end

            if not stale then return true end

            ClearVisionV2._LastRestartReason="MATCH_SESSION_CHANGED"
            ClearVisionV2.Stop()
        end

        -- Seed only fresh objects. If the HUD/pawn is still loading, FastTick calls
        -- this again every 0.2 s, so Classic/TDM startup is retried automatically.
        if IsValid(currentPC) then ClearVisionV2.Controller=currentPC end
        if IsValid(currentPawn) then ClearVisionV2.LocalPawn=currentPawn end
        if IsValid(currentCanvas) then ClearVisionV2.ESPCanvas=currentCanvas end
        return ClearVisionV2.Start()
    end

    _G.ClearVisionV2Runtime = ClearVisionV2
    _G.ClearVisionV2Start = function() return ClearVisionV2.Start() end
    _G.ClearVisionV2Stop = function() return ClearVisionV2.Stop() end
    _G.ClearVisionV2Sync = function() return ClearVisionV2.SyncEnabled() end
    _G.ClearVisionV2Update = function() return ClearVisionV2.Update() end
    _G.GetClearVisionV2Status = function()
        local pc=ResolveControllerFresh()
        local pawn=ResolveLocalPawnFresh(pc)
        local canvas=ResolveCanvasFresh()
        return {
            Build=ClearVisionV2.Build,
            Enabled=CV2Flag("EspV2Enabled", false),
            Active=ClearVisionV2.Active==true,
            Controller=IsValid(pc),
            Pawn=IsValid(pawn),
            Canvas=IsValid(canvas),
            TimerOwner=IsValid(ClearVisionV2.TimerOwner),
            EnemyCount=(ClearVisionV2.RealEnemyCount or 0)+(ClearVisionV2.BotEnemyCount or 0),
            LastRestartReason=ClearVisionV2._LastRestartReason,
        }
    end
end)

-- The original drove ClearVisionV2Sync from its main tick (0.2s). Same job here: start/stop with the switch,
-- and rebuild when the match / controller / canvas changes.
local function EspLoop()
    pcall(function()
        if _G.ClearVisionV2Sync then _G.ClearVisionV2Sync() end
    end)
    local ok, ticker = pcall(require, "common.time_ticker")
    if ok and ticker and type(ticker.AddTimerOnce) == "function" then
        ticker.AddTimerOnce(0.25, EspLoop)
    end
end
StartLater(5.0, EspLoop)
end
end)
-- ===== end of mod block =====

local class = require("class")
local CCharacterBase = require("GameLua.GameCore.Framework.CharacterBase")
local CBRPlayerCharacterBase = class(CCharacterBase, nil, BRPlayerCharacterBase)
return require("combine_class").DeclareFeature(CBRPlayerCharacterBase, {
  {
    SkyTransition = "GameLua.Mod.BaseMod.Gameplay.Feature.SkyControl.PlayerCharacterSkyTransitionFeature"
  },
  {
    CarryDeadBoxFeature = "GameLua.Mod.Library.GamePlay.Feature.CarryDeadBoxFeature"
  },
  {
    SpecialSuitFeature = "GameLua.Mod.Library.GamePlay.Feature.SpecialSuitFeature"
  },
  {
    TeleportPawnFeature = "GameLua.Mod.Library.GamePlay.Feature.TeleportPawnFeature"
  },
  {
    LifterControl = "GameLua.Mod.BaseMod.Gameplay.Feature.Player.CharacterLifterControlFeature"
  },
  {
    FinalKillEffect = "GameLua.Mod.BaseMod.Gameplay.Feature.Player.PlayerCharacterFinalKillEffectFeature"
  },
  {
    CampFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.Camp.PlayerCharacterCampFeature"
  },
  {
    BuildAircraftVehicleFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.PlayerCharacterBuildVehicleFeature"
  },
  {
    UnifiedBuildVehicleFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.UnifiedBuildVehicleFeature"
  },
  {
    CommonBornlandTransformFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.HeroPropFeature.CommonBornlandTransformFeature"
  },
  {
    ParachuteFormation = "GameLua.Mod.BaseMod.GamePlay.Feature.ParachuteFormationFeature"
  },
  {
    ParachuteSprint = "GameLua.Mod.BaseMod.GamePlay.Feature.Parachute.ParachuteSprintFeature"
  },
  {
    GeneralShowSpotFeature = "GameLua.Mod.BRMod.Gameplay.Feature.PlayerCharacterGeneralShowSpotFeature"
  },
  {
    FPPAnimMonitor = "GameLua.Mod.BaseMod.GamePlay.Feature.Player.FPPAnimMonitorFeature"
  },
  {
    FishingFeature = "GameLua.Mod.Library.GamePlay.Actor.Fishing.FishingFeature"
  },
  {
    PlayerThemeItemsFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.PlayerThemeItemsFeature"
  }
}, "BRPlayerCharacterBase")
