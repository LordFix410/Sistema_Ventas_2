IF OBJECT_ID(N'dbo.FIN_DEPOSITO_LOTE', N'U') IS NULL
    THROW 51520, 'Selecciona la base de ventas con el módulo de depósitos instalado.', 1;
IF COL_LENGTH(N'dbo.FIN_DEPOSITO_LOTE', N'CapitalDirecto') IS NULL
    ALTER TABLE dbo.FIN_DEPOSITO_LOTE ADD CapitalDirecto bit NOT NULL
        CONSTRAINT DF_FIN_DEPOSITO_LOTE_CapitalDirecto DEFAULT(0) WITH VALUES;
GO
