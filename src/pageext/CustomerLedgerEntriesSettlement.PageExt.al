pageextension 80002 "Customer Apply LLM Settlement" extends "Apply Customer Entries"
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
                    CustLedgerEntry: Record "Cust. Ledger Entry";
                    LLMImportMgmt: Codeunit "LLM Import Management";
                    SelectedEntryNos: List of [Integer];
                    TargetAmount: Decimal;
                begin
                    TargetAmount := GetTargetAmountToApply();
                    if TargetAmount = 0 then
                        Error('No hay cantidad disponible para liquidar.');

                    CustLedgerEntry.CopyFilters(Rec);
                    LLMImportMgmt.ClearCustomerAmountsToApply(CustLedgerEntry);
                    if not LLMImportMgmt.FindCustomerLinesForAmount(CustLedgerEntry, TargetAmount, SelectedEntryNos) then
                        exit;

                    LLMImportMgmt.ApplyCustomerAmountsToApply(SelectedEntryNos);
                    LLMImportMgmt.SetCustomerApplIds(SelectedEntryNos, TempApplyingCustLedgEntry, ResolveAppliesToId());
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
        if TempApplyingCustLedgEntry."Applies-to ID" <> '' then
            exit(TempApplyingCustLedgEntry."Applies-to ID");
        exit(CustEntryApplID);
    end;
}
