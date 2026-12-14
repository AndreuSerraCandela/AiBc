pageextension 50106 "Purchase Invoice LLM Import" extends "Purchase Invoice"
{
    actions
    {
        addlast(Processing)
        {
            action(ImportLinesFromPdfLlm)
            {
                ApplicationArea = All;
                Caption = 'Importar líneas desde PDF (LLM)';
                Image = Import;
                ToolTip = 'Abre el asistente para enviar un presupuesto en PDF al LLM y generar líneas de compra.';

                trigger OnAction()
                var
                    LLM: Codeunit "LLM Import Management";
                begin
                    LLM.OpenImportWorksheet(Rec);
                    CurrPage.Update(false);
                end;
            }
        }
    }
}
