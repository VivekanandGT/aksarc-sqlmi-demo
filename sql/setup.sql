-- Run by scripts/60-data.ps1 against the SQL MI primary as sqladmin.
-- sqlcmd variables: DbName, AppPassword, PbiPassword. Idempotent.

USE master;
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'demoapp')
    CREATE LOGIN demoapp WITH PASSWORD = '$(AppPassword)';
ELSE
    ALTER LOGIN demoapp WITH PASSWORD = '$(AppPassword)';
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'pbireader')
    CREATE LOGIN pbireader WITH PASSWORD = '$(PbiPassword)';
ELSE
    ALTER LOGIN pbireader WITH PASSWORD = '$(PbiPassword)';
GO

USE [$(DbName)];
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'demoapp')
BEGIN
    CREATE USER demoapp FOR LOGIN demoapp;
    ALTER ROLE db_datareader ADD MEMBER demoapp;
    ALTER ROLE db_datawriter ADD MEMBER demoapp;
END
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'pbireader')
BEGIN
    CREATE USER pbireader FOR LOGIN pbireader;
    ALTER ROLE db_datareader ADD MEMBER pbireader;
END
GO

-- Shared ASP.NET Core data-protection key ring, so sign-in cookies work on every app replica.
IF OBJECT_ID('dbo.DataProtectionKeys') IS NULL
    CREATE TABLE dbo.DataProtectionKeys (
        Id INT IDENTITY(1,1) PRIMARY KEY,
        FriendlyName NVARCHAR(MAX) NULL,
        Xml NVARCHAR(MAX) NULL
    );
GO

SELECT name FROM sys.database_principals WHERE name IN ('demoapp','pbireader');
GO
