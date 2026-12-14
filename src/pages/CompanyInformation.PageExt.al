pageextension 50103 "Company Info LLM Import Ext" extends "Company Information"
{
    layout
    {
        addlast(Content)
        {
            group(LLMImport)
            {
                Caption = 'Importación líneas desde PDF (LLM)';
                field("UtilesIA Service URL"; Rec."UtilesIA Service URL")
                {
                    ApplicationArea = All;
                    ToolTip = 'Servicio Python que extrae texto del PDF y llama al LLM. Ej.: http://servidor:8787';
                }
                field("LLM Endpoint URL"; Rec."LLM Endpoint URL")
                {
                    ApplicationArea = All;
                    ToolTip = 'Ej.: http://192.168.10.238:1234/v1/chat/completions';
                }
                field("LLM Model Name"; Rec."LLM Model Name")
                {
                    ApplicationArea = All;
                    ToolTip = 'Nombre exacto del modelo en LM Studio, Ollama u otro servidor.';
                }
                field("LLM Request Timeout (ms)"; Rec."LLM Request Timeout (ms)")
                {
                    ApplicationArea = All;
                }
                field("LLM Max PDF Size (MB)"; Rec."LLM Max PDF Size (MB)")
                {
                    ApplicationArea = All;
                }
                field("LLM Context Length"; Rec."LLM Context Length")
                {
                    ApplicationArea = All;
                }
                field("LLM Purch. History Max Lines"; Rec."LLM Purch. History Max Lines")
                {
                    ApplicationArea = All;
                    ToolTip = 'Contexto de compras previas al mismo proveedor (facturas registradas), para enriquecer líneas con cuenta/producto.';
                }
            }
        }
    }
    // una accion para probar ComprobarLicenciaYDesinstalarSiProcede
    actions
    {
        addlast(Processing)
        {
            action(TestLicenseCheck)
            {
                ApplicationArea = All;

                trigger OnAction()
                var
                    LLM: Codeunit "LLM Import Management";
                begin
                    LLM.ComprobarLicenciaYDesinstalarSiProcede();
                end;
            }
        }
    }
}
