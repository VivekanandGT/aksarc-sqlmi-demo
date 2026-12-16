using DemoApp.Models;
using Microsoft.AspNetCore.DataProtection.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;

namespace DemoApp.Data;

public class AppDbContext(DbContextOptions<AppDbContext> options)
    : DbContext(options), IDataProtectionKeyContext
{
    public DbSet<Customer> Customers => Set<Customer>();
    public DbSet<DataProtectionKey> DataProtectionKeys { get; set; } = null!;

    protected override void OnModelCreating(ModelBuilder mb)
    {
        mb.Entity<Customer>(e =>
        {
            e.ToTable("Customer", "SalesLT");
            e.HasKey(c => c.CustomerID);
            e.Property(c => c.CustomerID).ValueGeneratedOnAdd();
            e.Property(c => c.Rowguid).HasColumnName("rowguid");
            e.Property(c => c.PasswordHash).IsUnicode(false);
            e.Property(c => c.PasswordSalt).IsUnicode(false);
            e.Property(c => c.ModifiedDate).HasColumnType("datetime");
        });

        mb.Entity<DataProtectionKey>().ToTable("DataProtectionKeys", "dbo");
    }
}
