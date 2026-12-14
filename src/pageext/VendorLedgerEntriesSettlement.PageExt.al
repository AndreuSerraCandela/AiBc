pageextension 80001 "Vendor Apply LLM Settlement" extends "Apply Vendor Entries"
{
    actions
    {
        addlast(Processing)
        {
            action(FindLinesByAvailableAmount)
            {
                ApplicationArea = All;
                Caption = 'Liquidar por cantidad disponible (IA)';
                Image = SuggestLines;
                ToolTip = 'Busca líneas cuyo importe pendiente sume la cantidad disponible y rellena Importe a liquidar.';

                trigger OnAction()
                var
                    VendorLedgerEntry: Record "Vendor Ledger Entry";
                    LLMImportMgmt: Codeunit "LLM Import Management";
                    SelectedEntryNos: List of [Integer];
                    TargetAmount: Decimal;
                begin
                    TargetAmount := GetTargetAmountToApply();
                    if TargetAmount = 0 then
                        Error('No hay cantidad disponible para liquidar.');

                    VendorLedgerEntry.CopyFilters(Rec);
                    LLMImportMgmt.ClearVendorAmountsToApply(VendorLedgerEntry);
                    if not LLMImportMgmt.FindVendorLinesForAmount(VendorLedgerEntry, TargetAmount, SelectedEntryNos) then
                        exit;

                    LLMImportMgmt.ApplyVendorAmountsToApply(SelectedEntryNos);
                    LLMImportMgmt.SetVendorApplIds(SelectedEntryNos, TempApplyingVendLedgEntry, ResolveAppliesToId());
                    CalcApplnAmount();
                    CurrPage.Update(false);
                    Message('Se han liquidado %1 movimiento(s) por un total de %2.', SelectedEntryNos.Count(), TargetAmount);
                end;
            }
        }
    }

    local procedure GetTargetAmountToApply(): Decimal
    begin
        exit(Abs(AppliedAmount - PmtDiscAmount + ApplyingAmount + ApplnRounding));
    end;

    local procedure ResolveAppliesToId(): Code[50]
    begin
        if GenJnlLine."Applies-to ID" <> '' then
            exit(GenJnlLine."Applies-to ID");
        if TempApplyingVendLedgEntry."Applies-to ID" <> '' then
            exit(TempApplyingVendLedgEntry."Applies-to ID");
        exit(VendEntryApplID);
    end;
}
