tableextension 50100 "LLM Import Company Info" extends "Company Information"
{
    Caption = 'Información empresa – Importación LLM';

    fields
    {
        field(95100; "LLM Endpoint URL"; Text[250])
        {
            Caption = 'URL endpoint LLM';
            DataClassification = CustomerContent;
            ToolTip = 'URL completa del chat completions, p. ej. http://192.168.10.238:1234/v1/chat/completions';
        }
        field(95101; "LLM Model Name"; Text[100])
        {
            Caption = 'Nombre modelo LLM';
            DataClassification = CustomerContent;
            ToolTip = 'Nombre del modelo según el servidor LLM local.';
        }
        field(95102; "LLM Request Timeout (ms)"; Integer)
        {
            Caption = 'Tiempo máx. petición LLM (ms)';
            DataClassification = CustomerContent;
            InitValue = 120000;
            MinValue = 5000;
            MaxValue = 600000;
        }
        field(95103; "LLM Max PDF Size (MB)"; Integer)
        {
            Caption = 'Tamaño máx. PDF LLM (MB)';
            DataClassification = CustomerContent;
            InitValue = 15;
            MinValue = 1;
            MaxValue = 100;
        }
        field(95104; "LLM Context Length"; Integer)
        {
            Caption = 'Contexto modelo LLM (tokens)';
            DataClassification = CustomerContent;
            InitValue = 32768;
            MinValue = 4096;
            MaxValue = 524288;
            ToolTip = 'n_ctx del modelo en LM Studio. UtilesIA trunca el texto extraído del PDF antes de llamar al LLM.';
        }
        field(95105; "UtilesIA Service URL"; Text[250])
        {
            Caption = 'URL servicio UtilesIA (Python)';
            DataClassification = CustomerContent;
            ToolTip = 'Solo host y puerto, ej. http://192.168.10.238:8787 (sin /process). Si terminaba en /process, se corrige a /process-json automáticamente.';
        }
        field(95106; "LLM Purch. History Max Lines"; Integer)
        {
            Caption = 'Máx. líneas histórico compras (UtilesIA)';
            DataClassification = CustomerContent;
            InitValue = 100;
            MinValue = 0;
            MaxValue = 500;
            ToolTip = 'Líneas de facturas de compra registradas enviadas como contexto al LLM para sugerir producto/cuenta. 0 = no enviar histórico.';
        }
    }
}
