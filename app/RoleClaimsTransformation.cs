using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;

namespace DemoApp;

// Copies Entra app-role claims into the identity's role claim type,
// so User.IsInRole("Editor") works whatever claim mapping is in effect.
public class RoleClaimsTransformation : IClaimsTransformation
{
    public Task<ClaimsPrincipal> TransformAsync(ClaimsPrincipal principal)
    {
        if (principal.Identity is ClaimsIdentity id && id.IsAuthenticated)
        {
            var roles = principal.Claims
                .Where(c => c.Type == "roles" || c.Type == ClaimTypes.Role)
                .Select(c => c.Value)
                .Distinct()
                .ToList();

            foreach (var r in roles)
                if (!id.HasClaim(id.RoleClaimType, r))
                    id.AddClaim(new Claim(id.RoleClaimType, r));
        }
        return Task.FromResult(principal);
    }
}
